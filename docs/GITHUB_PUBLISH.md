# Publish BLACKBUG to GitHub

The prepared project is designed for the repository name `BlackRootSec/blackbug`.

## Create the repository

1. Sign in to the GitHub account that should own the project.
2. Open <https://github.com/new>.
3. Set **Repository name** to `blackbug`.
4. Choose **Private** initially. The project currently has no `LICENSE` file; decide on a license before making it a public open-source project.
5. Do not initialize the repository with a README, `.gitignore`, or license. This prepared folder already contains those project files (except a license).
6. Create the repository.

## Push from the extracted project folder

Install Git for your operating system and authenticate to GitHub using Git Credential Manager or GitHub CLI. Do not put a personal access token in a remote URL or commit it to a file.

```bash
cd blackbug-repo

git init -b main
git add .
git commit -m "Initial BLACKBUG project"
git remote add origin https://github.com/BlackRootSec/blackbug.git
git push -u origin main
```

If Git asks for your identity, set it locally (use the email associated with your GitHub account):

```bash
git config user.name "BlackRootSec"
git config user.email "YOUR_GITHUB_NOREPLY_OR_ACCOUNT_EMAIL"
```

Then repeat the commit and push commands.

## Optional: GitHub CLI

After installing and signing in with `gh auth login`, run this from the project directory instead of creating the repository in the browser:

```bash
git init -b main
git add .
git commit -m "Initial BLACKBUG project"
gh repo create BlackRootSec/blackbug --private --source . --remote origin --push
```

Use `--public` instead of `--private` only when you have deliberately chosen to publish the repository publicly and reviewed the licensing implications. If the repository name is already taken, choose another name and update the repository badge and clone links in `README.md`.

## Verify the upload

After pushing, open the repository page and confirm that `blackbug.sh`, `README.md`, `docs/`, `assets/`, and `.github/workflows/validate.yml` are present. The Actions tab should show the non-invasive validation workflow after the first push.
