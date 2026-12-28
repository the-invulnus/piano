import AppKit
import NocturneCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let store = PianoStore()
    private var window: NSWindow?
    private var rootViewController: RootViewController?
    private var metronomeMenuItem: NSMenuItem?
    private var sidebarMenuItem: NSMenuItem?
    private var sectionMenuItems: [AppSection: NSMenuItem] = [:]
    private var profileMenuItems: [SoundProfile: NSMenuItem] = [:]

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.mainMenu = buildMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1260, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "NOCTURNE"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.backgroundColor = Palette.ink
        window.minSize = NSSize(width: 960, height: 640)
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.delegate = self

        let root = RootViewController(store: store)
        let hostView = NSView(frame: NSRect(x: 0, y: 0, width: 1260, height: 780))
        hostView.autoresizingMask = [.width, .height]
        let rootView = root.view
        rootView.frame = hostView.bounds
        rootView.translatesAutoresizingMaskIntoConstraints = true
        rootView.autoresizingMask = [.width, .height]
        hostView.addSubview(rootView)
        window.contentView = hostView

        let restored = window.setFrameUsingName("NocturneMainWindow")
        window.setFrameAutosaveName("NocturneMainWindow")
        if !restored {
            window.center()
        }
        if window.frame.width < 960 || window.frame.height < 640 {
            window.setContentSize(NSSize(width: 1260, height: 780))
            window.center()
        }

        self.window = window
        self.rootViewController = root
        store.mainWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        store.start()
    }

    func applicationWillResignActive(_ notification: Notification) {
        store.handleResignActive()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: - Menus

    private func buildMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(
            menuItem("关于 NOCTURNE", action: #selector(showAbout), key: "")
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            menuItem("设置…", action: #selector(goSettings), key: ",")
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            menuItem("隐藏 NOCTURNE", action: #selector(NSApplication.hide(_:)), key: "h")
        )
        let hideOthers = menuItem(
            "隐藏其他",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            key: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(
            menuItem(
                "显示全部",
                action: #selector(NSApplication.unhideAllApplications(_:)),
                key: ""
            )
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            menuItem("退出 NOCTURNE", action: #selector(NSApplication.terminate(_:)), key: "q")
        )

        let playItem = NSMenuItem()
        mainMenu.addItem(playItem)
        let playMenu = NSMenu(title: "演奏")
        playMenu.delegate = self
        playItem.submenu = playMenu

        let playNav = menuItem("演奏台", action: #selector(goPlay), key: "1")
        let metroNav = menuItem("节拍器", action: #selector(goMetronome), key: "2")
        let songsNav = menuItem("示范曲库", action: #selector(goSongs), key: "3")
        let settingsNav = menuItem("设置", action: #selector(goSettings), key: "4")
        playMenu.addItem(playNav)
        playMenu.addItem(metroNav)
        playMenu.addItem(songsNav)
        playMenu.addItem(settingsNav)
        sectionMenuItems = [
            .play: playNav,
            .metronome: metroNav,
            .songs: songsNav,
            .settings: settingsNav,
        ]
        playMenu.addItem(.separator())

        let metronome = menuItem("开始 / 停止节拍器", action: #selector(toggleMetronome), key: "k")
        metronome.keyEquivalentModifierMask = [.command, .shift]
        playMenu.addItem(metronome)
        metronomeMenuItem = metronome

        playMenu.addItem(.separator())
        playMenu.addItem(menuItem("放大琴键", action: #selector(zoomIn), key: "="))
        playMenu.addItem(menuItem("缩小琴键", action: #selector(zoomOut), key: "-"))
        playMenu.addItem(menuItem("恢复默认音域", action: #selector(resetKeyboard), key: "0"))
        playMenu.addItem(.separator())

        for profile in SoundProfile.allCases {
            let action: Selector
            switch profile {
            case .studio: action = #selector(selectStudio)
            case .hall: action = #selector(selectHall)
            case .chamber: action = #selector(selectChamber)
            }
            let item = menuItem("\(profile.title)声场", action: action, key: "")
            playMenu.addItem(item)
            profileMenuItems[profile] = item
        }
        playMenu.addItem(.separator())

        let stopItem = menuItem("立即停止全部声音", action: #selector(stopEverything), key: ".")
        stopItem.keyEquivalentModifierMask = [.command, .shift]
        playMenu.addItem(stopItem)

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.delegate = self
        windowItem.submenu = windowMenu

        let sidebarItem = menuItem("收起侧边栏", action: #selector(toggleSidebar), key: "s")
        sidebarItem.keyEquivalentModifierMask = [.command, .option]
        windowMenu.addItem(sidebarItem)
        sidebarMenuItem = sidebarItem

        let fullScreen = NSMenuItem(
            title: "进入全屏",
            action: #selector(NSWindow.toggleFullScreen(_:)),
            keyEquivalent: "f"
        )
        fullScreen.keyEquivalentModifierMask = [.control, .command]
        windowMenu.addItem(fullScreen)

        windowMenu.addItem(.separator())
        windowMenu.addItem(menuItem("最小化", action: #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        windowMenu.addItem(menuItem("缩放", action: #selector(NSWindow.performZoom(_:)), key: ""))
        windowMenu.addItem(.separator())
        windowMenu.addItem(menuItem("前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), key: ""))
        NSApp.windowsMenu = windowMenu

        return mainMenu
    }

    private func menuItem(_ title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        metronomeMenuItem?.title = store.metronome.running ? "停止节拍器" : "开始节拍器"
        sidebarMenuItem?.title = store.sidebarCollapsed ? "展开侧边栏" : "收起侧边栏"
        for (section, item) in sectionMenuItems {
            item.state = store.section == section ? .on : .off
        }
        for (profile, item) in profileMenuItems {
            item.state = store.profile == profile ? .on : .off
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(toggleMetronome), #selector(selectStudio),
             #selector(selectHall), #selector(selectChamber), #selector(stopEverything):
            return store.enginePhase == .ready
        default:
            return true
        }
    }

    // MARK: - Actions

    @objc private func showAbout() {
        let credits = NSAttributedString(
            string: "离线钢琴工作台 · Salamander Grand Piano V3 (CC BY 3.0)",
            attributes: [
                .font: Typography.sans(10.5),
                .foregroundColor: Palette.secondary,
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "NOCTURNE",
            .applicationVersion: "1.0.0",
            .credits: credits,
        ])
    }

    @objc private func goPlay() {
        store.navigate(to: .play)
    }

    @objc private func goMetronome() {
        store.navigate(to: .metronome)
    }

    @objc private func goSongs() {
        store.navigate(to: .songs)
    }

    @objc private func goSettings() {
        store.navigate(to: .settings)
    }

    @objc private func toggleSidebar() {
        store.toggleSidebar()
    }

    @objc private func toggleMetronome() {
        store.toggleMetronome()
    }

    @objc private func zoomIn() {
        store.zoomKeyboard(by: 1.14)
    }

    @objc private func zoomOut() {
        store.zoomKeyboard(by: 1 / 1.14)
    }

    @objc private func resetKeyboard() {
        store.resetKeyboardWindow()
    }

    @objc private func selectStudio() {
        store.setProfile(.studio)
    }

    @objc private func selectHall() {
        store.setProfile(.hall)
    }

    @objc private func selectChamber() {
        store.setProfile(.chamber)
    }

    @objc private func stopEverything() {
        store.stopEverything()
    }
}

public enum NocturneApplication {
    @MainActor
    public static func run() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
    }
}
