import Quickshell
import Quickshell.Io
import QtQuick

ShellRoot {
    id: root

    // Load configuration from config.json
    FileView {
        path: Quickshell.shellPath("config.json")
        watchChanges: true
        onFileChanged: reload()

        JsonAdapter {
            id: configs
            property string wallpaper_path
            property string cache_path
            property string border_color
            property int item_width: 300
            property int item_height: 420
            property int border_width: 6
        }
    }

    // Instantiate the Carousel component
    Carousel {
        id: carousel
        defaultWallpaperFolder: configs.wallpaper_path
        
        // Pass configuration values to Carousel's cfg object
        cfg: ({
            "wallpaperDirectory": configs.wallpaper_path,
            "cachePath": configs.cache_path,
            "borderColor": configs.border_color,
            "itemWidth": configs.item_width > 0 ? configs.item_width : 300,
            "itemHeight": configs.item_height > 0 ? configs.item_height : 420,
            "borderWidth": configs.border_width >= 0 ? configs.border_width : 6,
            "overlayOpacity": 85,
            "cornerRadius": 12,
            "selectedScale": 140,
            "expandSelected": true,
            "expandMultiplier": 165,
            "expandHeightMultiplier": 100,
            "carouselMode": "infinite"
        })

        // Handle the wallpaper selection signal
        onWallpaperPicked: (fullPath, screenName) => {
            console.log("Selected wallpaper:", fullPath, "on screen:", screenName)
            Quickshell.execDetached(["bash", Quickshell.shellPath("commands.sh"), fullPath])
            Qt.quit()
        }

        // Manage application lifecycle: quit when the carousel overlay is closed (e.g., via Escape)
        property bool opened: false
        onOverlayVisibleChanged: {
            if (overlayVisible) {
                opened = true
            } else if (opened) {
                Qt.quit()
            }
        }
    }

    Component.onCompleted: {
        // Run cache generation on startup
        Quickshell.execDetached(["bash", Quickshell.shellPath("cache.sh"), Quickshell.shellDir])
        
        // Open the carousel overlay immediately
        carousel.open()
    }
}
