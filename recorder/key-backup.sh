#!/bin/zsh
# Puts a copy of the key that signs new versions into an encrypted disk image on the Desktop. A window asks for a new password for it.
# Neither the key nor the password is shown or saved anywhere else, and the open copy is gone when this ends.
set -e
cd "${0:A:h}"
backup=~/Desktop/"Mycelium key backup.dmg"
[[ ! -e $backup ]] || { echo "There is already a backup on the Desktop. Move it away first."; exit 1; }
[[ -x build/sparkle/release/bin/generate_keys ]] || ./sparkle.sh
open=$(mktemp -d)   # only this user can read it
trap 'rm -rf $open' EXIT INT TERM
build/sparkle/release/bin/generate_keys --account mycelium-release -x $open/key.txt > /dev/null
[[ -s $open/key.txt ]] || { echo "Stopped: the Keychain did not give out the key."; exit 1; }
ask() {
    osascript -e 'on run argv' -e 'activate' -e 'text returned of (display dialog (item 1 of argv) default answer "" with hidden answer with title "Mycelium key backup" buttons {"Cancel", "OK"} default button "OK" cancel button "Cancel")' -e 'end run' "$1"
}
question="Make up a new password for the backup of Mycelium's signing key. At least 12 characters. Save it in your Passwords app."
while true; do
    first=$(ask $question) && second=$(ask "Type the same password again.") || { echo "Stopped: no password, so no backup."; exit 1; }
    [[ $first == $second && ${#first} -ge 12 ]] && break
    question="The two were not the same, or shorter than 12 characters. Make up a new password for the backup."
done
print -rn -- $first | hdiutil create -quiet -encryption AES-256 -stdinpass -srcfolder $open -volname "Mycelium key" $backup
# The backup has to open again, with the same key in it.
print -rn -- $first | hdiutil attach -quiet -nobrowse -readonly -stdinpass -mountpoint $open/look $backup
cmp -s $open/key.txt $open/look/key.txt && same=yes
hdiutil detach -quiet $open/look
[[ -n $same ]] || { echo "Stopped: the backup does not hold the same key."; exit 1; }
echo "Made $backup. Save its password in the Passwords app, and move the file to another disk or device."
