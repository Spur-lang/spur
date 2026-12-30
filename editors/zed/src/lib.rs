#![forbid(unsafe_code)]

use zed_extension_api as zed;

struct SpurExtension;

impl zed::Extension for SpurExtension {
    fn new() -> Self {
        Self
    }

    fn language_server_command(
        &mut self,
        _language_server_id: &zed::LanguageServerId,
        worktree: &zed::Worktree,
    ) -> zed::Result<zed::Command> {
        let binary = worktree
            .which("spur")
            .or_else(|| worktree.which("spur3"))
            .ok_or_else(|| {
                "could not find `spur` or `spur3` on PATH; install SPUR or add it to PATH".to_string()
            })?;

        Ok(zed::Command {
            command: binary,
            args: vec!["lsp".to_string()],
            env: worktree.shell_env(),
        })
    }
}

zed::register_extension!(SpurExtension);
