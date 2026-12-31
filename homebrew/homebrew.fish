# Homebrew's software, after the system's, so nothing it installs takes the
# place of what the desktop runs on.
set -gx HOMEBREW_PREFIX /home/linuxbrew/.linuxbrew
set -gx HOMEBREW_CELLAR $HOMEBREW_PREFIX/Cellar
set -gx HOMEBREW_REPOSITORY $HOMEBREW_PREFIX/Homebrew
for dir in $HOMEBREW_PREFIX/bin $HOMEBREW_PREFIX/sbin
    contains $dir $PATH; or set -gx PATH $PATH $dir
end
set -a fish_complete_path $HOMEBREW_PREFIX/share/fish/vendor_completions.d
