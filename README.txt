isorespinner folder package

Keep assets/ beside the scripts. The scripts load their GRUB payload from that folder.

- isorespinner.sh: folder-based copy of the original script.
- isorespinner-v2.sh: folder-based v2 supporting Ubuntu-family desktop ISOs from 21.04 through 26.04, including EOL archive handling and the modern Casper minimal/standard/live layer layout.
- assets/: extracted GRUB-32 and EFI payload files; keep this folder beside the scripts.

Run a script from the directory where you want the work directory and resulting ISO, for example:

  /home/ubuntu/isorespinner-folder/isorespinner.sh -i /path/to/image.iso -b GRUB-32

For Ubuntu-family ISOs from 21.04 through 26.04:

  /home/ubuntu/isorespinner-folder/isorespinner-v2.sh -i /path/to/image.iso -b GRUB-32
