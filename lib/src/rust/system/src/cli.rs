use std::collections::HashSet;
use std::path::Path;
use std::sync::OnceLock;
use std::time::Duration;
use zbus::fdo::{RequestNameFlags, RequestNameReply};

pub(crate) struct CliReply {
    pub code: i32,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
}

impl CliReply {
    pub(crate) fn ok(stdout: impl Into<Vec<u8>>) -> Self {
        Self {
            code: 0,
            stdout: stdout.into(),
            stderr: vec![],
        }
    }

    pub(crate) fn fail(code: i32, text: impl Into<String>) -> Self {
        Self {
            code,
            stdout: vec![],
            stderr: text.into().into_bytes(),
        }
    }
}

pub(crate) fn start() {
    static STARTED: OnceLock<()> = OnceLock::new();
    STARTED.get_or_init(|| {
        tokio::spawn(serve());
    });
}

async fn serve() {
    let mut logged = HashSet::new();
    loop {
        let error = match own_name().await {
            Ok(connection) => {
                connection.closed().await;
                "Session D-Bus connection closed".into()
            }
            Err(error) => error.to_string(),
        };
        if logged.insert(error.clone()) {
            eprintln!("Bar CLI D-Bus: {error}");
        }
        tokio::time::sleep(Duration::from_secs(5)).await;
    }
}

async fn own_name() -> zbus::Result<zbus::Connection> {
    let connection = zbus::Connection::session().await?;
    connection
        .object_server()
        .at("/top/remya/bar/cli", Cli)
        .await?;
    match connection
        .request_name_with_flags("top.remya.bar.Cli", RequestNameFlags::DoNotQueue.into())
        .await?
    {
        RequestNameReply::PrimaryOwner | RequestNameReply::AlreadyOwner => Ok(connection),
        _ => Err(zbus::Error::NameTaken),
    }
}

struct Cli;

#[zbus::interface(name = "top.remya.bar.Cli1")]
impl Cli {
    async fn run(&self, args: Vec<String>, cwd: String, stdin: Vec<u8>) -> (i32, Vec<u8>, Vec<u8>) {
        let reply = dispatch(args, cwd, stdin).await;
        (reply.code, reply.stdout, reply.stderr)
    }
}

async fn dispatch(args: Vec<String>, cwd: String, stdin: Vec<u8>) -> CliReply {
    if let [command, args @ ..] = args.as_slice()
        && command == "shelf"
    {
        return crate::shelf::cli(args, Path::new(&cwd), &stdin).await;
    }
    match args.first().map(String::as_str) {
        Some("timer" | "stopwatch") => crate::time::cli(&args).await,
        _ => CliReply::fail(2, "Unknown command\n"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_unknown_and_empty_commands() {
        tokio::runtime::Builder::new_current_thread()
            .build()
            .unwrap()
            .block_on(async {
                for args in [vec!["unknown".into()], vec![]] {
                    let reply = dispatch(args, String::new(), vec![]).await;
                    assert_eq!(reply.code, 2);
                    assert!(reply.stdout.is_empty());
                    assert_eq!(reply.stderr, b"Unknown command\n");
                }
            });
    }
}
