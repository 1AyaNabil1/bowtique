<div align="center">

<img src="docs/banner.png" alt="Bowtique: dress up your Mac" width="100%">

**Pick a picture. Your wallpaper, app icons, folders and widgets all change to match.** 🎀

[**💗 Download Bowtique**](https://github.com/1AyaNabil1/bowtique/releases/latest) &nbsp;·&nbsp; [Install](#-get-dressed) &nbsp;·&nbsp; [See the looks](#-the-closet) &nbsp;·&nbsp; [Undo](#-changed-your-mind)

<img src="docs/app.png" alt="The Bowtique window, with a grid of looks and a light or dark switch" width="820">

</div>

## 🌸 What it does

- 🖼️ **41 looks in 4K**, from pink and bows to vintage florals and dreamy skies
- 📁 **Everything matches:** Bowtique finds the main color in the picture and uses it for your icons, folders and widgets
- 🌗 **Light and dark:** choose light or dark icons and folders for any look, or let them match your Mac
- 💞 **A different look for each desktop:** the colors change as you swipe between them (while Bowtique is open)
- 📸 **Your own pictures too:** drop them in a folder and they become looks
- ⌨️ **A quick picker:** press **⌃⌥⌘B** anywhere to change your look (while Bowtique is open)
- 💌 **Looks to share:** send one to a friend, and they drop it on their Bowtique window
- 📌 **Straight from Pinterest (coming in 1.2):** drag a pin into the window and Bowtique saves the picture, in the biggest size it can find
- 🎀 **One click to undo**, and your old look comes back

## ✨ New in 1.1

### 🌗 Light or dark icons
Pick **Light**, **Dark** or **Match My Mac** at the top of the window to change your icons, folders and widgets. Your picture and your Mac's own Dark Mode setting stay as they are.

### ⌨️ Change your look from anywhere
Press **⌃⌥⌘B** (Control, Option, Command and B) while Bowtique is open. Type to search, use the arrow keys to choose, and press Return to wear it. You can close the window, just don't quit the app.

<img src="docs/picker.png" alt="The quick picker, a strip of looks with a search field" width="820">

### 💌 Share a look
Click the share button on any picture and send it to a friend. They drop it on their Bowtique window, and it becomes a look.

### 🎁 Updates without downloading again
When a new version is out, Bowtique shows an **Update and Reopen** button. If you have 1.0, download 1.1 yourself this one time.

## 👛 Get dressed

You need a Mac with **Apple silicon (M1 or newer)** and **macOS 26 or newer**. So far it has only been tested on macOS 27.

1. Download **Bowtique.zip** from the [latest release](https://github.com/1AyaNabil1/bowtique/releases/latest) and open it.
2. Drag **Bowtique** into your **Applications** folder.
3. Open it. macOS will say it can't check the app, because I don't have a paid Apple developer account. Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

Then click any look you like. ✨

> **Styling another desktop?** Swipe to it, click Bowtique in the Dock, and pick a look there.

## 🎀 The closet

### 💕 All Things Girly
<img src="docs/all-things-girly.jpg" alt="Thirteen pink and cute looks" width="100%">

### 🌿 Cozy Vibes
<img src="docs/cozy-vibes.jpg" alt="Eighteen vintage wallpaper looks with stripes and florals" width="100%">

### 🌙 Dreamy Views
<img src="docs/dreamy-views.jpg" alt="Ten landscape and sky looks" width="100%">

The dot under each picture is the color your icons and folders get.

## 💅 Add your own pictures

Your pictures live in **Pictures → Bowtique**. Put a picture in any of the folders there and it becomes a look. Make a new folder and it becomes a new collection. PNG, JPG and HEIC all work.

To share a look, click the share button on its picture. Your friend gets a normal JPG, without hidden details like where a photo was taken. Pictures you drop on the Bowtique window go in **Shared with Me**.

**From Pinterest or the web (coming in 1.2):** click **+ Find on Pinterest** next to a collection. Your browser opens a search for wide wallpapers, and Bowtique stays on top so you can drag pins straight into it. While it stays on top, drags from Finder go there too, and so does pasting a copied picture or Pin link with ⌘V. Bowtique tries to find a larger version of each Pinterest picture (if it can't, you get the smaller one), and WebP, TIFF and GIF pictures are converted so they show up. Pictures go into the collection you clicked, or into a **Pinterest** collection. Bowtique skips a pin it recognizes as already in that collection, though the same picture saved some other way can still turn up twice. **Undo** on the little message moves a picture you just added to the Trash.

Pinterest pictures belong to the people who made them. Keep the ones you save for your own Mac.

Don't move or delete a picture while it's your wallpaper.

## 🩷 Changed your mind?

Click the curved arrow at the top of the window. Your old icon color comes back, along with the old wallpaper on the desktop you're on. Do the same on your other desktops.

If you used the same look on two desktops that had different wallpapers, Bowtique only remembers one of the two, so you may need to set the other again yourself.

To remove Bowtique, undo your look first, then delete the app and the **Pictures → Bowtique** folder.

## 🔒 Is it safe?

- It changes only the wallpaper and the icon, widget and folder color. Those are settings you can also change yourself in System Settings.
- It never asks for your password and collects nothing about you.
- It goes online only to ask GitHub for a newer version (when it opens and once a day, which you can turn off in the window; updates are signed, and Bowtique refuses any that aren't from me) and, from 1.2, to Pinterest, only when you drop or paste a Pinterest picture or link, to fetch that picture (it may try a few sizes). It keeps no cookies or accounts and makes no other requests.
- **Find on Pinterest** (coming in 1.2) opens a search in your browser, and the collection's name becomes part of that search. Pinterest sees it, so don't name a collection after something private.
- The app is in [`Bowtique.swift`](Bowtique.swift); the Pinterest import is in the `*+Bowtique.swift` files next to it.

**Good to know:** Apple has no official way for apps to change the icon color, so Bowtique uses the same private macOS feature that System Settings does. A future macOS update could break that part. Your wallpapers would still work.

<details>
<summary><b>🛠️ Build it yourself</b></summary>

<br>

You need Apple's command line tools (`xcode-select --install`). Full Xcode isn't needed.

```sh
git clone https://github.com/1AyaNabil1/bowtique.git
cd bowtique
./build.sh   # makes build/Bowtique.app and build/Bowtique.zip
./test-import.sh   # imports test pictures into a temporary folder; offline, changes nothing else
./test.sh    # applies a few looks, restores yours, and checks nothing else changed
```

`test.sh` briefly changes your real wallpaper and icon color, then puts them back.

</details>

## 🤝 Want to help?

Fixes, ideas and new looks are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first. It's short, and it says which pictures I can accept. Found a security problem? [Tell me privately](SECURITY.md).

## 🖼️ Picture credits

I made the app, **not the pictures**. They belong to the people and studios who created them, and Bowtique isn't connected to or approved by any of them.

- **Bunnies, Seashells, Strawberries, Leafy Vines, Dogs and Bones, Faint Flowers:** made from the *Playful Pink* Sims 4 set by **SNOOTYSIMS** ([website](https://www.snootysims.com) · [Patreon](https://www.patreon.com/snootysims))
- **All of Cozy Vibes:** made from *homey wallpapers #2* for The Sims 4 by **sonechko** ([Patreon](https://www.patreon.com/sonechk0))
- **Characters:** Marie © Disney · The Powerpuff Girls © Cartoon Network · Snoopy and Woodstock © Peanuts Worldwide · Hello Kitty © Sanrio · the castle in *Magic Castle* is inspired by Hogwarts from Harry Potter, © Warner Bros.
- **Pink Fade:** from [xmple.com](https://xmple.com)
- **Everything else** was collected from around the web, and I don't know who made it. If it's yours, tell me and I'll add your name.

**Is one of these yours and you'd like it removed?** [Open an issue](https://github.com/1AyaNabil1/bowtique/issues/new) and I'll take it down.

The code, app icon and banner are under the [MIT license](LICENSE). The pictures are not.

<div align="center">
<br>

Made with 💗 by [Aya](https://github.com/1AyaNabil1)

If Bowtique made your Mac cuter, leave a ⭐

</div>
