# The game on a Steam Deck

The game is not in the Steam store. You put the Linux download on the Deck yourself, once, in Desktop Mode. After that it starts from your library in Gaming Mode, like any other game.

You need:

- The Linux download for Intel and AMD: `zelda3-<version>-linux-x64.tar.gz`. The one with `arm64` in its name does not run on a Deck.
- Your own ROM of The Legend of Zelda: A Link to the Past (USA), a file that ends in `.sfc` or `.smc`.

Nothing has to be installed, and SteamOS stays as it is.

## Put it on the Deck

1. Press the **STEAM** button. Choose **Power**, then **Switch to Desktop**.
2. Get the download and your ROM into the **Downloads** folder: with the web browser, a USB stick or a memory card.
3. Open the file manager (the blue folder in the bar at the bottom) and go to **Downloads**.
4. Right-click the download. Choose **Extract**, then **Extract archive here**. You get a folder with the name `Zelda3`. The left trackpad's click, or **L2**, is the right mouse button.
5. Move the folder `Zelda3` to your **Home** folder. The game and your saves stay in it.
6. Leave the ROM in Downloads, or put it in the folder `Zelda3`. The game finds it in both.

## Add it to your library

1. Open the folder `Zelda3`.
2. Right-click the file `zelda3`. Choose **Add to Steam**. Take `zelda3`, not `zelda3-launcher`.
3. Double-click **Return to Gaming Mode** on the desktop.

If the menu has no **Add to Steam**: open Steam in Desktop Mode, choose **Games**, then **Add a Non-Steam Game to My Library**, then **Browse**. Pick the file `zelda3` and choose **Add Selected Programs**.

## Play

1. In Gaming Mode open your **Library** and go to the **Non-Steam** tab.
2. Start **zelda3**. The first start finds your ROM, builds the game data and opens the game, full screen in the shape of the Deck's screen.

If the game finds no ROM, it says so and shows the folder it looks in. Press **B** to quit, put the ROM there in Desktop Mode, and start the game again. A ROM on a memory card is found too, in the card's top folder or in `roms/snes`. A changed ROM, such as a fan-made version, is no ROM for this game. It can stay where it is.

- **Buttons:** the game reads the Deck's own controls. Each menu names the button as it is printed on the Deck. If a button does nothing, open the game's page in Steam, choose the controller icon, and take the layout **Gamepad**.
- **Settings:** press **Start**, then choose **Settings** at the bottom of the menu. You can also press both sticks at the same time.
- **On a television:** the picture has black bars at the sides, because it keeps the Deck's shape. Set **Aspect ratio** to 16:9 in the settings, on the page General.
- **Quit:** press the **STEAM** button and choose **Exit Game**. The game saves by itself.

## Update it

1. In Desktop Mode, extract the new download.
2. Copy its folder `Zelda3` over the old one, and choose to replace the files.

Your ROM, your saves and your settings are not in the download, so they stay. The game stays in your library too.

## Remove it

1. In Steam, open the game's page. Choose the gear, then **Manage**, then **Remove Non-Steam Game**.
2. In Desktop Mode, delete the folder `Zelda3`. Your saves are in its folder `saves`: copy them first if you want to keep them.

## What nobody tried yet

No real Steam Deck ran the game. We tested the same download on Linux with a Deck's screen size, the marks that Steam gives a game, and a copy of its virtual controller (`pc-tests.md`, L8). The names of the menus of SteamOS and Steam in this guide come from other people's guides.
