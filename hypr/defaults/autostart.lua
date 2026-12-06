hl.on("hyprland.start", function()
    hl.exec_cmd("uwsm-app -- mako")
    hl.exec_cmd("uwsm-app -- fcitx5 --disable notificationitem")
    hl.exec_cmd("uwsm-app -- swaybg -i ~/.config/hypr/theme/background.jpg -m fill")
    hl.exec_cmd("/usr/lib/hyprpolkitagent/hyprpolkitagent")
    -- animated wallpaper on top of swaybg, only on AC power (no-op until a video is picked)
    hl.exec_cmd("sleep 2 && uwsm-app -- arch-wallpaper watch")
    -- hypridle, waybar and the spot daemon are user services started with
    -- graphical-session.target (install.sh enables them): the desktop spot mod
    -- turns waybar on and off, and holds off idle locking with an inhibitor
    -- (idle-inhibit.service) while hypridle keeps running, to lock before suspend.

    -- Clipboard history for spot-config/clipboard.toml (SUPER+CTRL+V): cliphist stores everything copied.
    hl.exec_cmd("uwsm-app -- wl-paste --type text --watch cliphist store")
    hl.exec_cmd("uwsm-app -- wl-paste --type image --watch cliphist store")

    -- Slow app launch fix -- set systemd vars so services started later see the session env.
    hl.exec_cmd("systemctl --user import-environment $(env | cut -d'=' -f 1)"
        .. " && dbus-update-activation-environment --systemd --all")
end)
