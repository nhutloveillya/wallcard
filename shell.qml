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
            property int number_of_pictures
            property string border_color
            property int cache_batch_size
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
            "cacheSize": configs.cache_batch_size || 20,
            "itemWidth": 300,
            "itemHeight": 420,
            "borderWidth": 4,
            "overlayOpacity": 85,
            "cornerRadius": 12,
            "selectedScale": 110,
            "expandSelected": true,
            "carouselMode": "wrap"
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
