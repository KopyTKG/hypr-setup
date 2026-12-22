-- Extra autostart processes
hl.on("hyprland.start", function()
    -- hl.exec_cmd("uwsm app -- my-service")

    -- KWallet is opened from the login before Hyprland starts: systemd/user/arch-kwallet-pam.service

    -- Load the git-signing SSH key into gcr-ssh-agent at session start.
    -- First boot: arch-askpass (TUI gum prompt in a floating arch-askpass window)
    -- asks for the passphrase, stores it in KWallet (Secret Service, via libsecret).
    -- Every later session: the wallet is unlocked from the SDDM login → arch-askpass
    -- pulls the passphrase silently, ssh-add succeeds without a prompt. The wait
    -- gives the wallet a moment to open first.
    hl.exec_cmd("[ -f ~/.ssh/dev/dev_sign ] && sleep 3 && ssh-add ~/.ssh/dev/dev_sign")
end)
