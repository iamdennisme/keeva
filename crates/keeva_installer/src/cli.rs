//! Command-line parser for the Keeva single-file Windows installer.

use std::path::PathBuf;

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct InstallerArgs {
    pub uninstall: bool,
    pub uninstall_dir: Option<PathBuf>,
    pub silent: bool,
    pub all_users: bool,
    pub install_dir: Option<PathBuf>,
    pub desktop_shortcut: bool,
    pub launch_after_install: bool,
    pub elevated_relaunch: bool,
    pub close_running: bool,
}

impl InstallerArgs {
    pub fn parse<I, S>(iter: I) -> Result<Self, String>
    where
        I: IntoIterator<Item = S>,
        S: AsRef<str>,
    {
        let mut args = Self::default();
        let mut it = iter.into_iter().map(|s| s.as_ref().to_owned());
        while let Some(token) = it.next() {
            match token.as_str() {
                "--uninstall" => args.uninstall = true,
                "--uninstall-dir" => {
                    let value = it
                        .next()
                        .ok_or_else(|| "missing value for --uninstall-dir".to_owned())?;
                    args.uninstall_dir = Some(PathBuf::from(value));
                }
                "--silent" => args.silent = true,
                "--all-users" => args.all_users = true,
                "--dir" => {
                    let value = it
                        .next()
                        .ok_or_else(|| "missing value for --dir".to_owned())?;
                    args.install_dir = Some(PathBuf::from(value));
                }
                "--desktop-shortcut" => args.desktop_shortcut = true,
                "--launch" => args.launch_after_install = true,
                "--elevated-relaunch" => args.elevated_relaunch = true,
                "--close-running" => args.close_running = true,
                unknown => {
                    return Err(format!("unknown argument: {unknown}"));
                }
            }
        }
        if args.uninstall_dir.is_some() {
            args.uninstall = true;
        }
        Ok(args)
    }

    pub fn to_elevated_args(&self, install_dir: &str) -> Vec<String> {
        let mut out = vec!["--elevated-relaunch".to_owned()];
        if self.uninstall {
            out.push("--uninstall".to_owned());
            if !install_dir.is_empty() {
                out.push("--uninstall-dir".to_owned());
                out.push(install_dir.to_owned());
            }
        } else {
            if self.all_users {
                out.push("--all-users".to_owned());
            }
            if !install_dir.is_empty() {
                out.push("--dir".to_owned());
                out.push(install_dir.to_owned());
            }
            if self.desktop_shortcut {
                out.push("--desktop-shortcut".to_owned());
            }
            if self.launch_after_install {
                out.push("--launch".to_owned());
            }
        }
        if self.silent {
            out.push("--silent".to_owned());
        }
        if self.close_running {
            out.push("--close-running".to_owned());
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_install_upgrade_uninstall_and_rejects_unknown_flags() {
        let install = InstallerArgs::parse([
            "--all-users",
            "--dir",
            r"C:\Program Files\Keeva",
            "--desktop-shortcut",
            "--launch",
            "--silent",
        ])
        .unwrap();
        assert!(install.all_users);
        assert!(install.desktop_shortcut);
        assert!(install.launch_after_install);
        assert!(install.silent);
        assert!(!install.uninstall);
        assert_eq!(
            install.install_dir,
            Some(PathBuf::from(r"C:\Program Files\Keeva"))
        );

        let uninstall = InstallerArgs::parse([
            "--uninstall-dir",
            r"C:\Users\demo\AppData\Local\Programs\Keeva",
        ])
        .unwrap();
        assert!(uninstall.uninstall);
        assert!(uninstall.uninstall_dir.is_some());

        assert!(InstallerArgs::parse(["--dir"]).is_err());
        assert!(InstallerArgs::parse(["--bogus"]).is_err());
    }
}
