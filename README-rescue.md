# Strato Rettungssystem

- Das Strato-Server-Rettungssystem ist über die [Serverdetails-Seite](https://www.strato.de/apps/CustomerService) erreichbar (unter `Pakete` den relevanten Server anklicken).

![Rettungssystem](images/serverdetails-rettungssystem-starten.gif)

- Ist das Rettungssystem gestartet, kommt man erstmal nur noch über die Konsole
heran.

![Konsole starten](images/serverdetails-rettungssystem-console.gif)

- Beim Neustart wird das Grub-Menu der GNOME Partion Editor Live CD 
präsentiert.

![GParted Grub Menu](images/rescue-screen-gparted-menu-default.gif)

- Wählt man den default Eintrag (der erste)
__GParted Live (default settings)__ erscheinen zuerst Dialoge zur Tastatur-,
Sprach- und UI-Auswahl.

![Rescue Tastatur-Auswahl Policy](images/rescue-screen-001.gif)
![Rescue Tastatur-Layout Family](images/rescue-screen-002.gif)
![Rescue Tastatur-Layout ](images/rescue-screen-003.gif)
![Rescue Tastatur Variante](images/rescue-screen-004.gif)
![Rescue Tastatur Keymap](images/rescue-screen-005.gif)
![Rescue Sprach-Auswahl](images/rescue-screen-006.gif)
![Rescue UI-Auswahl](images/rescue-screen-007.gif)

- Wurde das default UI (0) gewählt, startet der Xserver mit einer mehr oder
weniger brauchbare Oberfläche.

![GParted Xserver](images/rescue-screen-Xserver.gif)

- Zwecks Notfall/Reparatur ist es vermutlich ausreichend. Allerdings ist es weder ein Ubuntu geschweigen denn eine zum Produktiv-System passende Version
(z.B. derzeit Debian sid alias experimental mit 6.18.5er kernel vs.
Ubuntu noble 24.04 mit 6.8.0er kernel). Gerade wenn man mit modernen
Filesystemen wie ZFS arbeitet, kann das katastrophale Folgen haben.

  Ergo sollte man zur Reparatur lieber den "eigenen" Kernel von 'nem Miniroot
auf der ESP oder eineentsprechende Live-Server-CD starten. Also Terminal öffnen
und mittels 'sudo reboot' Rettungssystem neu starten.

![GParted Xserver reboot](images/rescue-screen-Xserver-reboot.gif)

- Die umount Info beim Shutdown mit __`<ENTER>`__ bestätigen.

![GParted shutdown](images/rescue-screen-shutdown.gif)

- Im GParted-Grub-Menu wählen wir jetzt __uEFI firmware setup__.

![GParted Grub Firmware setup](images/rescue-screen-gparted-menu.gif)

- Im firmware setup Programm wählen wir nun den __Boot Manager__ aus.

![Firmware setup](images/rescue-screen-uEFI-FW-setup.gif)

- Im Firmware Boot Manager wählen wir nun via __UEFI Misc Device__ unsere ESP
aus (hinter der virtuellen DVD-ROM steckt die GParted-Live-DVD, die anderen Einträge beziehen sich auf das virtuelle Netzwerkinterface.)

![Firmware BootManager](images/rescue-screen-UEFI-bootmanager.gif)

- Daraufhin wird der bootloader auf der ESP gestartet - in unserem Fall also
der systemd bootd (ehemals Gummiboot) - und bekommen dessen Menu zu Gesicht:

![systemd boot menu](images/rescue-screen-systemd-boot-menu-selected.gif)

Nun können wir vom Rettungssystem aus unser Produktivsystem der Wahl oder die 
Live-Server-CD nach Gusto booten.

> [!CAUTION]
> Aber beachten: Solange das Rettungssystem auf der Serverdetailsseite nicht
> gestoppt wurde, landet man bei einem reboot wieder im GParted-Grub-Menu. Und
> dort geht es nicht weiter, bevor man manuell seine Auswahl getroffen hat!

> [!TIP]
> Prinzipiell kann man sich den Gang über
> __Firmware Setup | Boot Manager | UEFI Misc Device__ sparen und im
> Gparted Grub-Menu direkt __Local Operating system (if available)__
> auswählen. Daraufhin wird ebenfalls der Bootloader auf der ESP gestartet,
> aber leider wird dabei die Anzeige der Konsole geschrottet, so daß nicht
> wirklich was erkennbar ist. Alles gut, solange nach dem Ablauf des timeouts
> der default Kernel bootet und man sich wieder per ssh anmelden kann,
> anderenfalls wird's nervig, da es keinen `reboot`-Knopf für das
> Rettungssystem gibt.

- Final also immer Rettungssystem stoppen:

![Rescue stop](images/serverdetails-rettungssystem-stoppen.gif)
