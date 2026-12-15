# Strato-KVM-Server Installation (VC4-8)

Beschreibung der Installation von Ubuntu-Linux (hier 24.04) auf einem Strato-KVM-Server mittels Netboot von einem Live-Server CD image.


## Ausgangslage

Normalerweise konfiguriert man einen Netboot per DHCP-Server. Da wir das bei Strato nicht können (kein Subnetz mit einem zweiten Server besitzen), müssen wir die von Strato genutzte "Festplatte" dafür nutzen und den kernel inklusive
miniroot von dort booten (das Live-Servers CD image, welches auf irgendeinem per HTTP erreichbaren Server liegt, wird dann automat. in den RAM geladen und als `/` angeflanscht).

Leider ist die von Strato per default angelegte Partitionierung der zur Verfügung stehenden virtuellen Festplatte des KVM-Servers weder dafür noch für einen ordentlich eingerichteten Server sinnvoll:

```text
Number  Start (sector)    End (sector)  Size       Code  Name
   -               0               0   512 B                  MBR
   -               1              33   16.5 KiB               GPT
  14            2048           10239   4.0 MiB     EF02       Grub Stage 1.5
  15           10240          227327   106.0 MiB   EF00       ESP
  16          227328         2097152   913.0 MiB   EA00       ExtendedBoot
   1         2099200       503316446   239.0 GiB   8300       Linux
   -       503316447       503316479	16.5 KiB              GPT Backup
```

Interessanter und steinzeitlicher Weise bootet Strato das Produktivsystem
per legacy boot, weshalb der MBR als auch Platz für die Grub Stage 1.5 alias
grubcore.img benötigt wird. Für Grub stage 2 (grub config + zusätzl. Module)
verwendet Strato ne separate Partition was genauso unsinnig ist, da es
(aus welchen Gründen auch immer) schon eine EFI-Partition (ESP) gibt, wo der
Kram locker mit drauf kann, da muß nicht noch Platz und schon gar keine
separate Partition verschwendet werden.


## Der Plan

Erstaunlicher Weise bootet das Rettungssystem via UEFI! Das nutzen wir aus,
um per Netboot einen Live-Server zu starten, der dem zu installierenden
OS entspricht. Das Rettungssystem ist Debian-Schrott, nicht wirklich
kompatibel zu Ubuntu, und deshalb auch als Installer nicht brauchbar.

Als erstes partitionieren wir dann die Platte /dev/vda wie folgt neu:

```text
Number  Start (sector)    End (sector)  Size       Code  Name
   -               0               0   512 B                  MBR
   -               1              33   16.5 KiB               GPT
  15              40            2047   1004.0 KiB  EF02  grub Grub Stage 1.5
   1            2048         1050623   512.0 MiB   EF00  efi  ESP
   2         1050624       503316446   239.0 GiB   8300  zfs  Linux
   -       503316447       503316479   16.5 KiB               GPT Backup
```

Danach installieren wir Linux per debootstrap auf die ZFS-Partition.

Verwenden die low-level Methode debootstrap, da der Ubuntu-Installer namens
autoinstall alias subiquity nicht funktioniert/totaler Schrott ist,
genauso wie der cloud-init bloat, der zu dem auch absolut Scheiße
dokumentiert.

ZFS bietet uns den Vorteil, verschiedene Filesysteme je nach Zweck nutzen zu
können, ohne irgendwelche feste Grenzen setzen zu müssen und erleichtert uns
die Synchronisation bzw. erlaubt ein effizientes Backup ohne große Ressourcen-
und Zeitverschwendung. Ebenso sind snapshots und der Umgang damit goldwert.


## Vorbereitung

Wie gesagt, da wir keinen Bootserver im gleichen Subnetz und auch kein DHCP-Relay haben, brauchen wir erstmal eine lokale Linux-Installation, deren Bootvorgang wir so erweitern können, daß das Live-Server CD image aus der Ferne gebootet werden kann.

Um das ganze zuverlässig reproduzieren/wiederholen zu können, benutzen wir
als **Basis** eine **Neuinstallation** des Server seitens Strato.
Diese kann jederzeit via https://www.strato.de/apps/CustomerService nach dem
Login unter `Alle Pakete` durch Klicken auf `Aktion: STRATO VPS Linux VC4-8`
und dann weiter via `Übersicht` links und `Serverdetails` mittig angestoßen
werden und ist relativ fix fertig:

![Serverdetails](images/VC4-8-Serverdetails.gif)

Nach der Neuinstallation loggen wir uns mittels `ssh root@$IP` auf dem
System ein. Die IP findet man ebenfalls in der `Serverdetails` Übersicht.


Funktioniert das, schieben wir die Scripte aus diesem Orden zwecks Arbeitserleichterung hoch:

```sh
	scp *.sh *.kshlib 42_custom update-efi root@${IP}:
```

**Auf dem Basis-Server bereiten wir die gewünschte Installation wie folgt vor**:

1. Installation von ksh93 und tcsh. Die tcsh verwenden wir für den optionalen
_admin_ account, die ksh93 als Interpreter für die hochgeladenen Skripte:

	```sh
	./000_shells.sh
	```

1. Aktuelle Systeminfos einsammeln. Das ist optional, aber manchmal kann es
hilfreich sein zu wissen, wie das System nach der Neuinstallation eingerichtet
war:

	```sh
	./001_inventory.sh

    # anschließen einsammeln von der lokalen Maschine
	scp root@${IP}:/tmp/inventory.tar.gz ~/adm/strato/VC4-8/orig/
	```

1. ExtendedBoot-Partition löschen, Grub- und EFI-Partition (ESP) neu anlegen.
Da die ESP viel zu klein ist, müssen wir schon jetzt repartitionieren, machen
das aber so, daß das System bootfähig bleibt und installieren auch gleich
systemd-boot, den UEFI-Bootloader:

	```sh
	./003_mvGrub2efi.sh
	```

1. Live-Server-CD Boot einrichten. Da die ESP nun groß genug ist, können wir
Kernel und Miniroot herunterladen und installieren. Das Skript macht das so,
daß sowohl die UEFI-Booteinträge als auch das Grub-Menu entsprechend
aktualisiert wird und der Live-Server sowhol via Grub als auch via systemd-boot
gestartet werden kann. Wer möchte, kann natürlich die DEFAULT_ISO_URLS nach
Gusto gleich oben im Skript für sich anpassen.

	```sh
	./004_updateEfiLiveBootEntry.sh
	update-grub
	```

1. Server neustarten. Der letzte Befehl sollte grub so eingestellt haben
(siehe auch `/etc/default/grub.d/51-jel.cfg`), daß immer das Boot-Menu für
30 Sekunden bei Neustart des Servers sichtbar ist und erst dann der als
default eingestellte Eintrag zum Booten genutzt wird. Also Server neustarten:

	```sh
	reboot
	```

1. VNC-Konsole via Strato-Serverdetails-Seite starten.

	![Serverdetails](images/serverdetails-vnc-konsole.gif)

1. Live-Server starten.

	![Grub.Menu](images/grub-boot-menu-live-server.gif)

	Alternativ kann man den Live-Server auch über das Strato-Rettungssystem
starten, was eigenartiger Weise UEFI- und nicht legacy-BIOS-Boot benutzt.
Damit kann z.B. via UEFI-BIOS-BootManager der systemd-boot Bootloader
ausgeführt und über dessen Menu dann der jeweilige sich auf der ESP
befindliche Kernel+Miniroot gestartet werden (weitere Details in
README-rescue.md).

	> [!TIP]
	> Je nachdem, woher man das ISO-Image zieht, dauert das etwas - ist
	> derzeit ca. 3.5 GB groß! Also bei ner freien 1 Gbps-Leitung dauert das
	> rein rechnerisch mindestens 30s.

## Installation

Läuft der Live-Server, hat dieser nach dem Booten automatisch das Installationsprogramm gestartet. Nun ist folgendes zu tun:

1. Sprache auswählen. Der Installer startet automatisch und frag nach der zu
verwendenden Sprache. Ist im Prinzip egal, da der eh Schrott bzw. nicht zu gebrauchen ist, kann aber zumindest bis die Tastur-Auswahl kommt, das ganze Prozedere vereinfachen.

	![installer Sprache](images/installer-001-sprache.gif)

1. Installer Update. Da wir den eh nicht nutzen, ist das völlig Wurst - __Continue without updating__

	![installer Update](images/installer-002-update.gif)

1. Tastatur-Auswahl. Mit Pfeil-Taste hoch bzw. runter navigiert man zum jeweiligen Feld, stellt das gewünschte ein und schließt final mit __Done__ ab.

	![installer Keyboard](images/installer-003-keyboard.gif)

1. Install-Typ-Auswahl. __Ubuntu Server (minimized)__ und mit __Done__ weiter.

	![installer Type](images/installer-004-type.gif)

1. Netzwerk-Konfiguration. Hier haben wir die Möglichkeit, die Netzwerkeinstellungen anzupassen. In der Regel haut das alles so hin und können per __Done__ weiter gehen.

	![installer Type](images/installer-005-network.gif)

1. Proxy-Auswahl. Falls man einen Proxy benutzten möchte, kann man den jetzt angeben. Notwendig ist das in der Regel nicht und gehen via __Done__ weiter.

	![installer Type](images/installer-006-proxy.gif)

1. Ubuntu-Spiegel-Auswahl. Da wir noch 1-2 Pakete nachinstallieren müssen, ist
die Auswahl des zu verwendenden Ubuntu-Repositories (Paket-Spiegel) wichtig.
Per default ist das topologisch vermeintlich günstigste voreingestellt und
ok. Weiter mit __Done__.

	![installer Type](images/installer-007-pkgrepo.gif)

1. Disk Konfiguration. Wir wollen nicht die komplette disk löschen und wollen
auch unsere bereits eingerichtete Grub Stage 1.5- und EFI-Partition behalten.
Ebenfalls ist die Verwendung von nem LVM völliger Blödsinn - wir haben a) nur
eine virtuelle Disk und b) hat ZFS alles was wir brauchen. Also weiter ohne
sinnlosem overhead mit __Custome storage layout__ und __Done__.

	![installer Type](images/installer-008-disk.gif)

1. Storage Layout. Und hier sind wir schon an der Stelle, wo sowohl Ubuntu
Installer (Subiquity) als auch Debian Installer (Preseed) jämmerlich versagen,
und das ärgerlicher Weise schon seit *Dekaden*!

	Preseed läßt sich noch austricksen, in dem man in eine shell wechselt, das
rootfs dort konfiguriert und an /target mounted (ich habe dazu, solange es
den netboot installer noch gab (<= 20.04), immer
[ubuntu-part.sh](https://pkg.cs.ovgu.de/intern/ubuntu-part.sh) genutzt), aber beim Ubuntu Installer klappt das so nicht.

	![installer Type](images/installer-009-storage-layout-01.gif)

	Leider können wir hier die Partitionen weder tauschen, noch wird ZFS
unterstützt (hallo, nach 10 Jahren noch immer nicht? WTF! Das ist echt ne
absolut traurige Nummer).

	![installer Type](images/installer-009-storage-layout-02.gif)

	Also brechen wir hier ab und machen manuell von der shell aus weiter.

1. Shell aktivieren. Dazu drücken wir Strg+Z oder F2. Alternativ können wir auch über das Menu oben rechts via **Help | Enter shell**-starten.

	![installer Type](images/installer-010-shell.gif)

	Das sollte dann so aussehen:
	![installer Type](images/installer-010-shell-prompt.gif)

	> [!TIP]
	> Falls `<Strg>+<Taste>` nicht funktionieren zu scheint: Viele Tatstaturen
	> haben zwei `<Strg>`-Tasten - eine davon funktioniert meistens.

1. SSH server starten. Um einfacher arbeiten und copy-and-paste streßfrei
nutzen zu können, starten wir den SSH Server auf dem laufenden System. Sollte
normalerweise automatisch passieren, da i.d.R. aber die host keys fehlen oder
erst später generiert werden, schlägt der Start fehl. Also:

	```sh
	ssh-keygen -A
	systemctl restart ssh
	```

1. Account root nutzbar machen. Der *root* Account hat per default kein
gültiges Passwort (Hashwert ist auf `*` gesetzt, der nie Ergebnis einer der
für Passwörter verfügbaren Hash-Funktionen sein kann). Also am besten seine
eigenen public ssh keys in /root/.ssh/authorized_keys2 ablegen (oder mit
`passwd root` ein neues Paßwort für root temporär setzen). Z.B. für Nutzer
_me_ und Rechner _mybox.de_:

	```sh
	scp me@mybox.de:.ssh/authorized_keys2 /root/.ssh/
	```

1. SSH Zugang testen. Für IP die IP-Adresse des Strato-Servers benutzen
(siehe auch `ip a`) oder, falls selbiger schon im DNS registriert ist,
seinen {F|U}QDN halt:

	```sh
	me@mybox >  ssh root@${IP}
	```

1. Hochladen unserer Skripte. Der Einfachheit halber schieben wir wieder alle hoch, so wie nach der Neuinstallation (siehe oben).

	```sh
	scp *.sh *.kshlib 42_custom update-efi root@${IP}:
	```

1. Installation starten. Da die Skripte die ksh93 benutzen, die aber leider
nicht per default installiert ist, installieren wir sie und starten
anschließend die Installation des OS:

	```sh
	apt install -y ksh
	./010_bootstrap-ubuntu.sh
	```

	Der debootstrap Lauf endet mit mehreren Warnings (W), daß ein Fehler beim
	konfigurieren der base packages aufgetreten ist. Da die debian/Ubuntu pre- und post install Skripte leider öfters mangelhaft sind, müssen wir das
	akzeptieren - ist aber auch kein Beinbruch, wird späte automat. gefixt.

	Bei der systemd-boot installation kommt ein `Too many arguments` Fehler
	ebenfalls wieder beim Abarbeiten des post install scripts: Ist halt nicht
	POSIX conform - fixen wir ebenfalls später automatisch.

1. System neu starten.

	```sh
	reboot
	```

1. Originalzustand sichern. Das tun wir nun effizient und ratz fatz in dem
wir uns auf dem Server per ssh einloggen, den package cache löschen und einen
ZFS snapshot von / und /var erstellen:

	```sh
	apt clean
	zfs snapshot -r rpool/ROOT/linux@initial
	zfs snapshot rpool/gw/local/home/admin@initial
	```

1. Lokale Anpassungen.
	- Passwort für root, admin setzen. Da man sich als root via ssh einloggen
	  kann, sollte das das erste sein, was man macht. Default Paßwörter zu nutzen,
	  egal, wie gut/schlecht verschlüsselt, sind selten eine gute Idee!
	- für KVM normalerweise überflüssige Pakete beseitigen
		- amd64-microcode (1 MB)
		- intel-microcode (21 MB)
		- linux-firmware (650 MB)
		- linux-modules-6.8.0-31-generic inkl. kernel + extra (166 MB)
		- linux-modules-extra-6.8.0-124-generic (112 MB)

		```text
		> df -h
		Filesystem                 Size  Used Avail Use% Mounted on
		tmpfs                      788M  736K  787M   1% /run
		rpool/ROOT/linux           205G  398M  205G   1% /
		tmpfs                      3.9G     0  3.9G   0% /dev/shm
		tmpfs                      5.0M     0  5.0M   0% /run/lock
		rpool/ROOT/linux/var       205G  102M  205G   1% /var
		tmpfs                      1.0G     0  1.0G   0% /tmp
		/dev/vda1                  511M  150M  362M  30% /boot/efi
		rpool                      205G  128K  205G   1% /rpool
		rpool/gw/local             205G  128K  205G   1% /local
		rpool/VARSHARE             205G  128K  205G   1% /var/share
		rpool/gw                   205G  128K  205G   1% /rpool/gw
		rpool/gw/local/home        205G  128K  205G   1% /local/home
		rpool/gw/local/home/admin  205G  256K  205G   1% /local/home/admin
		tmpfs                      788M  8.0K  788M   1% /run/user/101
		```

		```text
		> zfs list
		NAME                        USED  AVAIL  REFER  MOUNTPOINT
		rpool                      25.5G   205G    96K  /rpool
		rpool/ROOT                  499M   205G    96K  none
		rpool/ROOT/linux            499M   205G   398M  /
		rpool/ROOT/linux/var        101M   205G   101M  legacy
		rpool/VARSHARE               96K   205G    96K  /var/share
		rpool/dump                 8.00G   213G    56K  -
		rpool/gw                    496K   205G    96K  /rpool/gw
		rpool/gw/local              400K   205G    96K  /local
		rpool/gw/local/home         304K   205G    96K  /local/home
		rpool/gw/local/home/admin   208K   205G   208K  /local/home/admin
		rpool/swap                 17.0G   222G    60K  -
		```

	- falls dann doch mal was schiefgehen sollte:

		```sh
		ssh root@{IP} mkdir /boot/efi/misc
		scp recovery-pkgs.sh recovery-mount.sh root@{IP}:/boot/efi/misc/
		```

	- bei Bedarf IPv6 aktivieren - siehe `/etc/systemd/network/*`
	- lokale policies aktivieren: Wir lassen hier z.B. `ubuntu-post.sh`
	  laufen, was so einige Debian/Ubuntu-Krank/Eigenheiten wegradiert. Bitte
	  erst drüberschauen/anpassen, bevor es laufen gelassen wird!!!
	- Grub-Menu-Timeouts anpassen - siehe `/etc/default/grub.d/51-jel.cfg`
	- systemd-boot Timeouts anpassen - siehe `/boot/efi/loader/loader.conf`
	- sshd Modifikationen überprüfen. Siehe `/etc/ssh/sshd_config.d/*`

## 010_bootstrap-ubuntu.sh - Things to know before you go

- Das script löscht die vorhandene Linux-Partition und legt stattdessen eine ZFS
Partition mit i.d.R anderer Geometrie an!
- kvm Einträge in /usr/lib/tmpfiles.d/static-nodes-permissions.conf werden
auskommentiert (siehe auch `bootd-update.sh`)
- viele IMHO unnötige per default installierte Pakete werden in der postinstall
Phase gelöscht. Siehe env var `RM_PKGS` im Skript.
- um auf jeder Maschine (egal ob GZ oder NGZ) eine stabile, sinnvolle user base
zu haben, wird `fixUidGids()` benutzt - per default prinzipiell ein Aufruf von
http://pkg.cs.ovgu.de/intern/fixUidGids.sh
- Das automat. Erstellen von in `/usr/lib/sysusers.d/` definierten Accounts via
systemd wird durch entsprechende Links in  `/etc/sysusers.d/` unterbunden.
Schwachmatische Account-Namen wie `www-data` statt `webservd` etc. wollen wir
nicht haben. Maßgeblich diesbzgl. ist Solaris, was nun mal zuerst da war und
mehr als 80/20 durchdacht ist ;-).
- Es wird ein Account 'admin' eingerichtet, der primär als Operator-Account
genutzt werden sollte (alles als user 'root' zu tun, ist selten eine gute Idee).
- die systemd-bootd scripte `/var/lib/dpkg/info/systemd-boot.postinst` und
`/etc/initramfs/post-update.d/systemd-boot` sind nicht POSIX-Standard-konform,
fehlerhaft und werden gefixt bzw. gelöscht. Ebenso
`/etc/kernel/post{inst,rm}.d/zz-systemd-boot`. Bei updates beachten und ggf.
`bootd-update.sh` nutzen, um den Kram wieder ins Lot zu bringen.
  Will man händisch einen neuen Kernel zum systemd-boot-Menu hinzufügen,
  `/usr/sbin/update-efi` statt `add-kernel` benutzen. Ersteres wird auch
  automatisch bei der Installation eines neuen Kernels via
  `/etc/initramfs/post-update.d/efi` aufgerufen.
- Um die Grub-Menüs zu aktualisieren, sollte man immer `update-grub` nach
Aktualisierung der systemd-boot MenÜs aufrufen: `/etc/grub.d/42_custom` sorgt
dafür, daß aus den systemd-boot Lade-Einträgen (siehe `bootctl list`)
entsprechende Grub-Menü-Einträge erzeugt werden.
- `/etc/grub.d/10_linux_zfs` ist durch Entzug des Execute-Bits deaktiviert: Das
script ist totaler Schrott, genauso wie der ZFS-Support von Grub (d.h. genauer
dessen zfs module). Wer aber gerne Trouble haben oder mit uralt ZFS-Versionen
arbeiten möchte, kann das wieder aktivieren - tut nicht weh, funktioniert aber
mit modernem ZFS halt nicht.
- `/etc/initramfs-tools/initramfs.conf` wurde so angepaßt, daß es nur noch
die direkt erkennbaren zum Booten notwendigen Module ins Miniroot koppiert
(siehe `MODULES=` Einstellung). Damit wird das erzeugte Minioot alias initrd
von ca. 80 auf 20 MB reduziert - bootet damit viel fixer und hat weniger
unnötigen Ballast an Bord.
- das Netzwerk ist statisch auf IPv4 eingestellt - siehe  `/etc/systemd/network/`.
Wer zusätzlich IPv6 oder DHCP nutzen möchte, muß das entsprechend nachtragen.
- per default ist swap konfiguriert, kann aber u.U. kritisch sein:
phys. RAM erschöpft => swap wird aktiviert => swap ergo ZFS will RAM, is aber
keiner mehr da => System hängt. Um das Problem zu minimieren, ist
`vm.swappiness=10` (siehe `/etc/sysctl.d/20-swapiness.conf`) gesetzt.
Hoffen wir mal, das sich mal jemand findet, das zu fixen ...
- `/etc/apt/sources.list.d/csmd.list` aktiviert das Repository mit unseren
eigenen gefixten Paketen. Z.B. das Debian/Ubuntu sendmail-Paket ist sowas von
kaputt und krank, da wundert es kaum, daß keiner mehr sendmail machen will. Gibt
noch andere Pakete (VictoriaMetrics, GPU-Monitoring, Grafana, die es mit den
jeweiligen Verbesserungen, Optimierungen nirgends gibt).
Via `/etc/apt/preferences.d/csmd` bekommen sie die höchste Priorität.
- installiert das Paket `root` eine simple sudo-Alternative. Konfiguriert man
die `/etc/root.conf` entsprechend, kann man z.B. den jeweiligen Befehl als
konfigurierter Nutzer ausführen, indem man einfach ein '+ ' voranstellt. Für
mehr Infos siehe `man root`.

## Dienste, die man erstmal nicht braucht (auf ner Strato-KVM)

- nfs-server.service
- nfs-blkmap.service
- fsidd.service
- irqbalance.service
- rpcbind.service
- nfs-client.target
- RSS-Gesamtverbrauch (phys. RAM) nach dem Booten: ~ 126 MiB

## Troubleshooting

Sollte aus welchem Grund das System mal richtig hart abschmieren, einfach der
Stecker gezogen werden, so daß der ZFS-Pool nicht ordentlich exportiert werden
konnte, könnte es sein, daß Linux diesen Zustand erkennt und den Pool nicht
wieder importiert (weil es denkt, wird noch von wem anders genutzt), ergo auch
kein / hat. Mit den aktuellen Einstellungen wird der Boot-Vorgang unterbrochen
und man landet am `(initramfs)` prompt. Hier importiert man dann manuell den Pool wie folgt:

```sh
zpool import -f -N rpool
exit
```

Will man, daß verschiedene Pfade zuerst nach den relevante Geräten durchsucht
werden, kann man diese explizit mit `-d *pfad*` (auch mehrere verschiedene)
vorgeben. Das `-N` ist wichtig - sorgt dafür, daß nur der Pool importiert, aber
keines der vorhandenen ZFS automatisch eingehangen wird. Das Einhängen wird
dann vom Bootprozeß erledigt, der fortgesetzt wird, sobald man mit exit die
initramfs shell verlassen hat. Möchte man / an ein anderes Verzeichnis
(z.B. `/target`) mounten, kann man die Option `-R /target` mitgeben - dann wird
alles im rpool relativ zu `/target/` gemountet, was zwecks Repartur hilfreich
sein kann. In dem Fall müssen nach erledigter Arbeit aber alle eingehangenen
ZFS wieder ausgehangen und der rpool exportiert werden. Danach weiter wie
gehabt.

> [!IMPORTANT]
> Damit man einen `(initramfs)` prompt im Fehlerfall bekommt ist es extrem
> wichtig, daß die Kernel-Start-Parameter ein `console=tty1` als letzten
> console-Parameter stehen hat. Bei den default Neuinstallationen Stratos 
> enthalten die Startparamter `console=tty1 console=ttyS0`. Im Fehlerfall sieht
> man dann nichts (nur die Kernelausgaben wie geladenen Module etc.) aber weder
> irgendwelche Debug/Fehler-Messages der Bootskripte noch den `(initramfs)` 
> prompt. Es scheint, als ob der Kernel hängt. Tut er aber nicht, sondern
> wartet auf `ttyS0` auf weitere Befehle. `ttyS0` ist aber offensichtlich nicht
> mit der VNC-Konsole verbunden. Deshalb entweder `console=ttyS0 console=tty1`
> verwenden, oder `console=ttyS0` komplett weglassen. In den Strato-FAQ ist
> derzeit nirgends zu finden, wo mit ttyS0 verbunden ist.

Will man mal händisch temp. Bootparameter für einen einzelnen Eintrag 
vornehmen, sollte man dies in einer *.conf in `/boot/efi/loader/entries/` tun.
Beste Praxis, eine bestehende *.conf in eine ähnlich benannte im gleichen 
Verzeichnis kopieren und die Kopie dann nach Gusto anpassen. Per `update-grub`
wird dann auch die `/boot/efi/grub/gub.cfg` synchronisiert.
Bevor man das tut, jedoch immer nochmal mit `bootctl list` checken, ob alles
so ist, wie gewünscht.
