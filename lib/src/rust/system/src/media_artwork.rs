use reqwest::{Client, StatusCode, Url, dns, header, redirect};
use std::io;
use std::net::IpAddr;
use std::sync::{Arc, OnceLock};
use std::time::Duration;

const MAX_BYTES: usize = 5 * 1024 * 1024;
const MAX_URL_LENGTH: usize = 8192;
const MAX_REDIRECTS: usize = 4;
const TIMEOUT: Duration = Duration::from_secs(5);

pub(crate) async fn fetch(source: &str) -> Option<Vec<u8>> {
    if source.len() > MAX_URL_LENGTH {
        return None;
    }
    let url = Url::parse(source).ok()?;
    tokio::time::timeout(TIMEOUT, download(url)).await.ok()?
}

async fn download(mut url: Url) -> Option<Vec<u8>> {
    for hop in 0..=MAX_REDIRECTS {
        if !allowed_url(&url) {
            return None;
        }
        url.set_fragment(None);
        let mut response = client()?.get(url.clone()).send().await.ok()?;
        match response.status() {
            StatusCode::MOVED_PERMANENTLY
            | StatusCode::FOUND
            | StatusCode::SEE_OTHER
            | StatusCode::TEMPORARY_REDIRECT
            | StatusCode::PERMANENT_REDIRECT
                if hop < MAX_REDIRECTS =>
            {
                let location = response.headers().get(header::LOCATION)?.to_str().ok()?;
                if location.len() > MAX_URL_LENGTH {
                    return None;
                }
                let next = url.join(location).ok()?;
                if url.scheme() == "https" && next.scheme() != "https" {
                    return None;
                }
                url = next;
            }
            StatusCode::OK => {
                if response
                    .content_length()
                    .is_some_and(|n| n > MAX_BYTES as u64)
                {
                    return None;
                }
                let mut bytes = Vec::new();
                while let Some(chunk) = response.chunk().await.ok()? {
                    if chunk.len() > MAX_BYTES - bytes.len() {
                        return None;
                    }
                    bytes.extend_from_slice(&chunk);
                }
                return (!bytes.is_empty()).then_some(bytes);
            }
            _ => return None,
        }
    }
    None
}

fn client() -> Option<&'static Client> {
    static CLIENT: OnceLock<Option<Client>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            Client::builder()
                .redirect(redirect::Policy::none())
                .referer(false)
                .no_proxy()
                .no_gzip()
                .no_brotli()
                .no_deflate()
                .no_zstd()
                .retry(reqwest::retry::never())
                .pool_max_idle_per_host(0)
                .dns_resolver(Arc::new(PublicDns))
                .build()
                .ok()
        })
        .as_ref()
}

struct PublicDns;

impl dns::Resolve for PublicDns {
    fn resolve(&self, name: dns::Name) -> dns::Resolving {
        Box::pin(async move {
            // The transport receives only checked addresses and does not resolve again.
            let hostname = format!("{}.", name.as_str().trim_end_matches('.'));
            let mut addresses = tokio::net::lookup_host((hostname, 0))
                .await?
                .filter(|address| public_address(address.ip()))
                .peekable();
            if addresses.peek().is_none() {
                return Err(io::Error::new(
                    io::ErrorKind::PermissionDenied,
                    "No public artwork address",
                )
                .into());
            }
            Ok(Box::new(addresses) as dns::Addrs)
        })
    }
}

fn allowed_url(url: &Url) -> bool {
    if !matches!(url.scheme(), "http" | "https")
        || !url.username().is_empty()
        || url.password().is_some()
        || url.port() == Some(0)
        || url.as_str().len() > MAX_URL_LENGTH
    {
        return false;
    }
    let Some(host) = url.host_str() else {
        return false;
    };
    if let Ok(address) = host.trim_matches(['[', ']']).parse() {
        return public_address(address);
    }
    let domain = host.trim_end_matches('.');
    domain.contains('.')
        && ![".localhost", ".local", ".internal", ".home.arpa", ".onion"]
            .iter()
            .any(|suffix| domain.ends_with(suffix) || domain == &suffix[1..])
}

fn public_address(address: IpAddr) -> bool {
    // Exclude IANA special-purpose prefixes alongside multicast and reserved space.
    match address.to_canonical() {
        IpAddr::V4(ip) => !matches!(
            ip.octets(),
            [0 | 10 | 127 | 224..=255, ..]
                | [100, 64..=127, ..]
                | [169, 254, ..]
                | [172, 16..=31, ..]
                | [192, 168, ..]
                | [192, 0, 0 | 2, _]
                | [192, 31, 196, _]
                | [192, 52, 193, _]
                | [192, 88, 99, _]
                | [192, 175, 48, _]
                | [198, 18 | 19, ..]
                | [198, 51, 100, _]
                | [203, 0, 113, _]
        ),
        IpAddr::V6(ip) => {
            matches!(ip.segments()[0], 0x2000..=0x3fff)
                && !matches!(
                    ip.segments(),
                    [0x2001, 0..=0x01ff | 0x0db8, ..]
                        | [0x2002, ..]
                        | [0x2620, 0x004f, 0x8000, ..]
                        | [0x3fff, 0..=0x0fff, ..]
                )
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_nonpublic_addresses_and_credentials() {
        for url in [
            "http://127.1/",
            "http://0x7f000001/",
            "http://0.0.0.0/",
            "http://[::ffff:192.168.0.1]/",
            "http://[::1]/",
            "http://[::]/",
            "http://[fe80::1]/",
            "http://[fd00::1]/",
            "http://[64:ff9b::7f00:1]/",
            "http://[2002:7f00:1::1]/",
            "http://[2001:db8::1]/",
            "http://[3fff::1]/",
            "http://100.64.0.1/",
            "http://169.254.169.254/",
            "http://192.0.2.1/",
            "http://198.18.0.1/",
            "http://224.0.0.1/",
            "http://240.0.0.1/",
            "http://localhost./",
            "http://device.local./",
            "http://router.home.arpa/",
            "https://example.net:0/",
            "https://user:pass@example.net/",
            "file:///tmp/cover.png",
        ] {
            assert!(!allowed_url(&Url::parse(url).unwrap()), "{url}");
        }
        for url in [
            "https://example.net/",
            "http://8.8.8.8/",
            "https://[2606:4700:4700::1111]/",
        ] {
            assert!(allowed_url(&Url::parse(url).unwrap()), "{url}");
        }
    }
}
