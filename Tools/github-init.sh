#!/bin/bash
# Ajazz Control — macOS configuration for the AJAZZ AK980 V2
# Written by d991d — https://github.com/d991d
# https://github.com/d991d/ajazz-control
# MIT licensed.
# Put this project on GitHub: create the repository, push, turn on the download
# page, and cut the first release.
#
#   ./Tools/github-init.sh <github-username> [repo-name]
#
# Uses the GitHub CLI when it is installed. Without it, everything git can do
# locally still happens and the script prints the two things left to click.
set -e
cd "$(dirname "$0")/.."

OWNER="$1"
REPO="${2:-ajazz-control}"

if [ -z "$OWNER" ]; then
    echo "usage: ./Tools/github-init.sh <github-username> [repo-name]"
    echo "example: ./Tools/github-init.sh d991d ajazz-control"
    exit 1
fi

echo "==> pointing the README at $OWNER/$REPO"
# The download page works this out from its own URL at runtime; the README
# cannot, so its links get filled in here.
sed -i '' "s|OWNER/REPO|$OWNER/$REPO|g; s|cd REPO|cd $REPO|g" README.md

echo "==> preparing the repository"
[ -d .git ] || git init -b main
git add -A
git commit -m "Ajazz Control: macOS configuration app for the AJAZZ AK980 V2" \
    2>/dev/null || echo "  (nothing new to commit)"
git tag -f v1.0.0 >/dev/null

if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
    echo "==> creating $OWNER/$REPO on GitHub"
    if gh repo view "$OWNER/$REPO" >/dev/null 2>&1; then
        echo "  it already exists — pushing to it"
        git remote remove origin 2>/dev/null || true
        git remote add origin "https://github.com/$OWNER/$REPO.git"
        git push -u origin main
    else
        gh repo create "$OWNER/$REPO" --public --source=. --remote=origin \
            --description "Configure the AJAZZ AK980 V2 from macOS — lighting, TFT screen, key remapping, and live sports scores" \
            --push
    fi

    echo "==> turning on the download page"
    gh api -X POST "repos/$OWNER/$REPO/pages" \
        -f "source[branch]=main" -f "source[path]=/docs" >/dev/null 2>&1 || \
    gh api -X PUT "repos/$OWNER/$REPO/pages" \
        -f "source[branch]=main" -f "source[path]=/docs" >/dev/null 2>&1 || \
        echo "  could not set it automatically — Settings → Pages → main / docs"

    echo "==> tagging v1.0.0, which builds and publishes the app"
    git push -f origin v1.0.0

    cat <<DONE

Done.

  Repository     https://github.com/$OWNER/$REPO
  Download page  https://$OWNER.github.io/$REPO/
  Build progress https://github.com/$OWNER/$REPO/actions

GitHub is building the app now — a few minutes — and when it finishes the
download button on that page starts working by itself.
DONE
    exit 0
fi

# ---------------------------------------------------------------- no gh ----
git remote remove origin 2>/dev/null || true
git remote add origin "https://github.com/$OWNER/$REPO.git"

cat <<MANUAL

Everything local is ready and committed. The GitHub CLI is not set up, so three
steps are left. The easiest fix is to install it — then re-run this script and
it does all three for you:

    brew install gh && gh auth login && ./Tools/github-init.sh $OWNER $REPO

Otherwise, do it by hand:

  1. Create the repository
     Open https://github.com/new
       Owner: $OWNER      Name: $REPO      Public
       Do NOT tick "Add a README" — this project already has one.

  2. Push
     git push -u origin main
     git push -f origin v1.0.0

     GitHub will ask for a password. It does not accept your account password:
     make a token at https://github.com/settings/tokens?type=beta with
     "Contents: read and write" on this repository, and paste that instead.

  3. Turn on the download page
     https://github.com/$OWNER/$REPO/settings/pages
       Source: Deploy from a branch    Branch: main    Folder: /docs
       Save.

Pushing the tag starts the build. When it finishes:

  Repository     https://github.com/$OWNER/$REPO
  Download page  https://$OWNER.github.io/$REPO/
  Build progress https://github.com/$OWNER/$REPO/actions

MANUAL
