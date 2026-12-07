# Kumdo-fruit-ninja
A Vision Pro kendo game: calibrate any light stick as your shinai and cut the flying fruit.

## Working together

Never commit straight to `main`. For each change:

```sh
git switch main && git pull          # start from the latest
git switch -c yourname/short-topic   # your own branch
# ...edit, then:
git add -A && git commit -m "fix: what changed"
git push -u origin HEAD              # then open a pull request on GitHub
```

If `main` moved while you were working, run `git pull --rebase origin main` and resolve any
conflicts before merging. Don't force-push `main`.

## Build and test

- Logic tests: `cd CoreTests && swift test`
- Headset: put your device ID in `.device-id`, then run `./deploy-avp.sh`
