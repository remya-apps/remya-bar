use super::{add_files, add_text, clear, copy, open, paste, remove, selected, show, start, undo};
use crate::cli::CliReply;
use std::os::unix::ffi::OsStrExt;
use std::path::Path;

const HELP: &str = "\
Usage: remya_bar shelf [COMMAND]

  list [--json]              List shelf items (default)
  add PATH...                Stage files or directories
  add -                      Stage text from stdin
  paths [-0|--null] [ID...]  Print staged file paths
  copy ID...                 Copy items
  open ID...                 Open files or links
  keep ID...                 Keep items
  unkeep ID...               Allow items to expire
  rm ID...                   Remove items from the shelf
  clear [--all]              Clear unkept items, or all items
  undo                       Restore the last removal
  paste                      Stage clipboard contents
  show                       Open the shelf
  --help                     Show this help
";

#[derive(Debug, PartialEq, Eq)]
enum Request<'a> {
    Help,
    List { json: bool },
    Add(&'a [String]),
    AddText,
    Paths { null: bool, ids: Vec<u32> },
    Copy(Vec<u32>),
    Open(Vec<u32>),
    Keep(Vec<u32>, bool),
    Remove(Vec<u32>),
    Clear(bool),
    Undo,
    Paste,
    Show,
}

fn parse_ids(args: &[&str]) -> Option<Vec<u32>> {
    args.iter()
        .map(|arg| arg.parse().ok().filter(|id| *id != 0))
        .collect()
}

fn parse(args: &[String]) -> Option<Request<'_>> {
    let words: Vec<_> = args.iter().map(String::as_str).collect();
    Some(match words.as_slice() {
        ["--help"] => Request::Help,
        [] | ["list"] => Request::List { json: false },
        ["list", "--json"] => Request::List { json: true },
        ["add", "-"] => Request::AddText,
        ["add", paths @ ..] if !paths.is_empty() && !paths.contains(&"-") => {
            Request::Add(&args[1..])
        }
        ["paths", "-0" | "--null", ids @ ..] => Request::Paths {
            null: true,
            ids: parse_ids(ids)?,
        },
        ["paths", ids @ ..] => Request::Paths {
            null: false,
            ids: parse_ids(ids)?,
        },
        [
            command @ ("copy" | "open" | "keep" | "unkeep" | "rm"),
            ids @ ..,
        ] if !ids.is_empty() => {
            let ids = parse_ids(ids)?;
            match *command {
                "copy" => Request::Copy(ids),
                "open" => Request::Open(ids),
                "keep" => Request::Keep(ids, true),
                "unkeep" => Request::Keep(ids, false),
                _ => Request::Remove(ids),
            }
        }
        ["clear"] => Request::Clear(false),
        ["clear", "--all"] => Request::Clear(true),
        ["undo"] => Request::Undo,
        ["paste"] => Request::Paste,
        ["show"] => Request::Show,
        _ => return None,
    })
}

pub(crate) async fn cli(args: &[String], cwd: &Path, stdin: &[u8]) -> CliReply {
    let Some(request) = parse(args) else {
        return CliReply::fail(2, "Invalid shelf arguments. See: remya_bar shelf --help\n");
    };
    match execute(request, cwd, stdin).await {
        Ok(output) => CliReply::ok(output),
        Err(error) => CliReply::fail(1, format!("{error}\n")),
    }
}

async fn execute(request: Request<'_>, cwd: &Path, stdin: &[u8]) -> Result<Vec<u8>, String> {
    match request {
        Request::Help => return Ok(HELP.into()),
        Request::List { json } => return list(json).await,
        Request::Add(paths) => {
            let ids = add_files(paths.iter().map(|path| cwd.join(path)).collect()).await?;
            return Ok(ids
                .iter()
                .map(|id| format!("{id}\n"))
                .collect::<String>()
                .into_bytes());
        }
        Request::AddText => {
            let text = std::str::from_utf8(stdin).map_err(|_| "Text must be UTF-8")?;
            let id = add_text(text.trim_end_matches(['\r', '\n']).into()).await?;
            return Ok(format!("{id}\n").into_bytes());
        }
        Request::Paths { null, ids } => {
            let items = if ids.is_empty() {
                start().await.lock().await.state.items.clone()
            } else {
                selected(&ids).await?
            };
            let mut output = Vec::new();
            for path in items.iter().filter_map(|item| item.kind.path()) {
                output.extend_from_slice(path.as_os_str().as_bytes());
                output.push(if null { 0 } else { b'\n' });
            }
            return Ok(output);
        }
        Request::Copy(ids) => copy(ids).await?,
        Request::Open(ids) => {
            for id in ids {
                open(id).await?;
            }
        }
        Request::Keep(ids, value) => {
            super::mutate(move |state| {
                for id in ids {
                    state.keep(id, value)?;
                }
                Ok(())
            })
            .await?
        }
        Request::Remove(ids) => remove(ids).await?,
        Request::Clear(all) => clear(all).await?,
        Request::Undo => undo().await?,
        Request::Paste => {
            paste().await?;
        }
        Request::Show => show().await?,
    }
    Ok(Vec::new())
}

async fn list(json: bool) -> Result<Vec<u8>, String> {
    start().await;
    let snapshot = super::updates().borrow().clone();
    if json {
        let mut items = Vec::new();
        for item in snapshot.items {
            let is_file = matches!(item.kind.as_str(), "file" | "directory");
            let text = if is_file {
                None
            } else {
                Some(super::text(vec![item.id]).await?)
            };
            items.push(serde_json::json!({
                "id": item.id,
                "kind": item.kind,
                "title": item.title,
                "path": is_file.then_some(item.path),
                "text": text,
                "size": item.size,
                "added": chrono::DateTime::from_timestamp_millis(item.added_ms)
                    .map(|time| time.to_rfc3339_opts(chrono::SecondsFormat::Millis, true)),
                "kept": item.kept,
                "auto": item.auto_staged,
                "used": item.used
            }));
        }
        let mut output = serde_json::to_vec(&items).map_err(|error| error.to_string())?;
        output.push(b'\n');
        return Ok(output);
    }
    if snapshot.items.is_empty() {
        return Ok(b"Shelf is empty\n".to_vec());
    }
    use std::fmt::Write;
    let mut output = format!("{:>10} {:<9} {:>12} TITLE\n", "ID", "KIND", "SIZE");
    for item in snapshot.items {
        let title = item.title.replace(char::is_control, " ");
        writeln!(
            output,
            "{:>10} {:<9} {:>12} {title}",
            item.id, item.kind, item.size
        )
        .unwrap();
    }
    Ok(output.into_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_commands_and_modes() {
        let args = |words: &[&str]| words.iter().map(|s| (*s).into()).collect::<Vec<String>>();
        assert_eq!(parse(&[]), Some(Request::List { json: false }));
        assert_eq!(parse(&args(&["--help"])), Some(Request::Help));
        assert_eq!(
            parse(&args(&["list", "--json"])),
            Some(Request::List { json: true })
        );
        assert_eq!(parse(&args(&["add", "-"])), Some(Request::AddText));
        assert_eq!(
            parse(&args(&["add", "a b", "./-"])),
            Some(Request::Add(&args(&["a b", "./-"])))
        );
        for flag in ["-0", "--null"] {
            assert_eq!(
                parse(&args(&["paths", flag, "4", "2"])),
                Some(Request::Paths {
                    null: true,
                    ids: vec![4, 2]
                })
            );
        }
        assert_eq!(
            parse(&args(&["paths"])),
            Some(Request::Paths {
                null: false,
                ids: vec![]
            })
        );
        assert_eq!(
            parse(&args(&["clear", "--all"])),
            Some(Request::Clear(true))
        );
        assert_eq!(
            parse(&args(&["unkeep", "12"])),
            Some(Request::Keep(vec![12], false))
        );
        for words in [
            &["list", "--all"][..],
            &["add"],
            &["add", "-", "a"],
            &["paths", "-0", "-0"],
            &["copy"],
            &["rm", "0"],
            &["open", "4294967296"],
            &["undo", "10"],
        ] {
            assert_eq!(parse(&args(words)), None, "{words:?}");
        }
    }
}
