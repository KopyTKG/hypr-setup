-- Extra env variables
-- hl.env("MY_GLOBAL_ENV", "setting")

-- NOTE: FZF_DEFAULT_OPTS (Tokyo Night palette) lives in ~/.config/environment.d/fzf.conf
-- so shells outside Hyprland pick it up too.

-- Where hyprshot saves screenshots (PRINT keys and menu → Capture).
hl.env("HYPRSHOT_DIR", os.getenv("HOME") .. "/Pictures/Screenshots")
