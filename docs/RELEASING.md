# Publishing Posture Coach on GitHub

## Create the repository

Use `posture-coach` as the repository name. Choose **Private** while reviewing the source and release. Choose **Public** when you want the source to be visible. If you want people to download the app while keeping the code private, use a separate public repository with a short project README and attach the binaries to its Releases page.

If you want others to be able to reuse or modify the Posture Coach code, choose a license for the project. The bundled third-party components have their own notices in `windows/Resources/`. [GitHub’s guide to repository licensing](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository)

### With GitHub Desktop

Add the local `posture-coach` folder using **File → Add Local Repository**. Sign in, review the source files, and create the first commit. Choose **Publish repository** and set its visibility. [GitHub Desktop publishing instructions](https://docs.github.com/en/desktop/adding-and-cloning-repositories/adding-an-existing-project-to-github-using-github-desktop?platform=mac)

### With Git

Create an empty repository on GitHub without initializing it with a README, a license, or a `.gitignore`. Run these commands from the local `posture-coach` folder and replace the uppercase placeholders. Use the GitHub no-reply address shown in your email settings if you want to keep your personal email out of public commit history. [GitHub’s Git import guide](https://docs.github.com/en/migrations/importing-source-code/using-the-command-line-to-import-source-code/adding-locally-hosted-code-to-github) · [GitHub’s commit email guide](https://docs.github.com/en/account-and-profile/how-tos/email-preferences/setting-your-commit-email-address)

```sh
git config user.name "YOUR NAME"
git config user.email "YOUR_GITHUB_NOREPLY_EMAIL"
git add .
git commit -m "Initial Posture Coach source"
git remote add origin https://github.com/OWNER/posture-coach.git
git push -u origin main
```

## Create the first release

1. In your GitHub repository, go to **Releases → Draft a new release**.
2. Create the tag `v1.1.0-beta.1` from the commit with the corresponding source. Use **Posture Coach 1.1 beta** as the title and paste the [draft release notes](releases/v1.1.0-beta.1.md).
3. Attach `Posture Coach.dmg` and `Posture Coach.exe` as release assets. The build commands in the [README](../README.md) produce local test packages. Select **Set as a pre-release** and save the draft until you're ready to share it. [GitHub’s release guide](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository)

For a general public rollout, sign the macOS app with Developer ID and notarize the disk image. Sign the Windows executable, then confirm live camera access, calibration, and reminders on a Windows PC using the downloaded build. The existing development packages use a local Mac signature and an unsigned Windows build. [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution/)
