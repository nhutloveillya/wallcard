# Wallcard
a simple quickshell wallpaper picker.

![preview](./preview.png)

## Requirements

- quickshell

## Installation

Clone this repo to quickshell config folder

```bash
git clone https://github.com/nhutloveillya/wallcard.git ~/.config/quickshell/wallcard
```

## Configuration

You can copy config.json.example to your new config

Example config:

```json
{
    "wallpaper_path": "$HOME/Pictures/Wallpapers",
    "cache_path": "$HOME/.cache/quickshell/thumbs/",
    "number_of_pictures": 7,
    "cache_batch_size": 70
} 
```

Moreover, you can change wallpaper changing command in `command.sh`

Example for swww:

```bash
swww img $1 -t grow --transition-duration 1
```

or for noctalia v5 wallpaper:

```
noctalia msg wallpaper-set $1
```

You can change the number of pictures cached async at the same time by changing `cache_batch_size`. Making it zero or less will try to cache all the images at the same time

> [!WARNING]
> Trying to cache all the images at the same time could severly affect your performance. Do it only when the number of wallpapers is a managable amount

`number_of_pictures` changes the number of pictures that are shown on the screen at a time

## How to use

You can launch wallcard with this commmand:
```bash
qs -c wallcard
```

Add this line to your wm keybind
### Hyprland

```
bind = $mainMod, w, exec, quickshell -c wallcard
```

### Niri

```
Mod+W { spawn-sh "qs -c wallcard"; }
```

## Credits

- This is a fork of [iamsurjog/hyprquickpaper](https://github.com/iamsurjog/hyprquickpaper)
- Carousel from [motor-dev/wallpaperCarousel](https://github.com/motor-dev/wallpaperCarousel)
- Inspired by [ilyamiro](https://github.com/ilyamiro/nixos-configuration)
