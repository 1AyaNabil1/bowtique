# Contributing to Bowtique 🎀

Thank you for wanting to help! Everyone is welcome, and these rules keep the app safe for the people who use it. Please be kind to each other here. I may hide comments or block people who aren't.

## How to send a change

1. **Is it big?** [Open an issue](https://github.com/1AyaNabil1/bowtique/issues/new/choose) first, so you don't spend time on something I can't merge. Small fixes can go straight to a pull request.
2. **Fork** the repo and make your change on a new branch. You don't need to be added to the repo.
3. **Build and test it.** You need an Apple silicon Mac with macOS 26 or newer and Apple's command line tools (`xcode-select --install`).
   ```sh
   ./build.sh
   ./test-import.sh   # offline, uses a temporary folder
   ```
   If you changed how looks are applied or undone, also run `./test.sh`. It changes your real wallpaper and icon color for a moment, then puts them back.
4. **Open a pull request** to `main`. Keep it to one change, and add a screenshot if it changes how something looks.

I review every pull request myself, and I'm the only one who merges. I may ask for changes or say no, even to good work, to keep the app small.

## What Bowtique must always do

- Change **only** the wallpaper and the icon, folder and widget color. Never Terminal, the accent color, Dark Mode or anything else.
- Undo cleanly, so people get their old look back.
- Leave pictures as they are. The dark style changes icons, folders and widgets, never the picture.
- Collect nothing about people, and go online only for what the README lists. Any new connection needs an issue first.
- Build with the command line tools alone, with no added packages.

## Pictures

Please add a picture only if **you made it** or **its license clearly allows sharing it here**. Say where it came from, who made it and what the license is.

I can't take cartoon, film or game characters, logos, or pictures from Pinterest or Google with no known maker. Some older pictures here don't meet this rule. That isn't a reason to add more.

## Please leave these to me

- Version numbers and releases
- Update signing: `sign.swift`, the public key and the update address in `Bowtique.swift`

If you find a problem in one of them, open an issue. If it's a security problem, follow [SECURITY.md](SECURITY.md) instead.

## License

By sending a change, you confirm you have the right to share it, and you agree that your code is released under this repo's [MIT license](LICENSE). Pictures keep their own license.
