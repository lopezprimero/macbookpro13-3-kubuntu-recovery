# Recuperación de una MacBook Pro 2016 (A1707) con Kubuntu 26.04

[English](README.md) | [Español](README.es.md)

**Informe de experiencia, 1 de diciembre de 2026.** MacBook Pro de 15 pulgadas, identificador `MacBookPro13,3`, apodada Descabezada porque se retiró el conjunto de pantalla averiado. Se utiliza un monitor externo por USB-C/HDMI. Este documento registra una recuperación exitosa en una máquina concreta; no es un instalador universal ni un paquete oficial. Complementa las instrucciones de los proyectos originales.

## Resultados

| Componente | Resultado observado |
|---|---|
| T1 inicialmente en recuperación (`05ac:1281`) | Regenerado; `05ac:8600` persistente tras apagado |
| Wi-Fi Broadcom | Conexión automática mediante temporizador provisional de potencia |
| Touch Bar | Pantalla, tacto, controles de volumen y luz del teclado operativos en KDE |
| Altavoces y micrófono | Operativos con controlador CS8409 externo; audio comprobado después del reinicio final |
| Touch ID | Dos dedos registrados; índice izquierdo reconocido antes y después del reinicio |
| SSH | Administración remota recuperada automáticamente |
| Arranque | 13,150 s reportados por systemd frente a aproximadamente 154 s iniciales |

No se integró Touch ID con PAM, sudo, inicio de sesión ni bloqueo de pantalla. No se probó la cámara (ausente), suspensión/reanudación, Bluetooth, comportamiento térmico, estabilidad prolongada ni futuras actualizaciones del núcleo. En el reinicio final no se repitieron individualmente todas las pruebas del micrófono y de los controles de Touch Bar, aunque habían funcionado anteriormente. El resultado no constituye una auditoría de seguridad biométrica.

## 0. Entorno y precauciones

Sistema inicial: Kubuntu 24.04.5, kernel HWE `7.0.0-44-generic`. Sistema final: Kubuntu 26.04.1 (Resolute), mismo kernel, systemd 259, KDE Plasma. Se recuperó el firmware antes de actualizar la distribución y se instaló T1Bridge después. Versiones observadas: t1-revive 0.1.5, T1Bridge 0.1.12, paquete comunitario Ubuntu 0.1.12-1, controlador de audio commit abreviado `1931615`. Faltan los hashes Git exactos de los otros tres repositorios; no se debe asumir que las ramas actuales son idénticas.

**Antes de modificar particiones o firmware**, respalda los datos EFI de Apple de esta misma máquina, verifica la copia y guárdala cifrada fuera del disco. Respalda también Linux. Mantén alimentación eléctrica, conexión estable, terminal local y acceso por contraseña. No utilices firmware de otra Mac ni regeneres un T1 que ya funciona simplemente por seguir esta guía. Lee las advertencias originales; las herramientas y los servicios de firma de Apple pueden cambiar. Los bloques siguientes son pasos de trabajo condicionados, no un script para ejecutar sin revisar.

No publiques archivos EFI, datos de calibración, números de serie, ECID, tickets, nonces, direcciones de hardware, estado biométrico ni registros privados de restauración. Este repositorio contiene únicamente documentación.

## 1. Recuperar el firmware T1

Inicialmente `lsusb` mostraba `05ac:1281` y faltaba `EFI/APPLE/EMBEDDEDOS`. Se respaldó EFI antes de restaurar. Confirma la ruta de la partición EFI con `findmnt` y `lsblk`; aquí era `/boot/efi`. Ejemplo de respaldo (adapta las rutas, conserva el archivo privado):

```bash
mkdir -p ~/respaldo-mac ~/mac-t1
sudo tar -C /boot/efi -czf "$HOME/respaldo-mac/efi-original.tar.gz" EFI
sudo chmod 600 "$HOME/respaldo-mac/efi-original.tar.gz"
sudo tar -tzf "$HOME/respaldo-mac/efi-original.tar.gz" >/dev/null
```

Instala dependencias de compilación y ACPI; consulta los requisitos de la revisión utilizada en [t1-revive](https://github.com/niconistal/t1-revive).

```bash
sudo apt install git build-essential dkms linux-headers-$(uname -r) acpi-call-dkms
sudo modprobe acpi_call
cd ~/mac-t1
git clone https://github.com/niconistal/t1-revive
cd t1-revive
# Seleccionar y verificar la revisión auditada correspondiente a 0.1.5.
bash build.sh
sudo bash bin/t1-revive version
sudo bash bin/t1-revive preflight
sudo bash bin/t1-revive regenerate --dry-run
```

Una comprobación de paquetes específica de Arch no aplicaba en Ubuntu; se verificaron manualmente las dependencias. No ignores otras comprobaciones fallidas. Tras revisar el respaldo y la simulación, se ejecutó:

```bash
sudo systemd-inhibit --what=sleep:idle --mode=block \
  --why="Apple T1 firmware recovery" bash bin/t1-revive regenerate
```

Las siete etapas terminaron correctamente. `lsusb` pasó a `05ac:8600`. Aparecieron `combined.memboot`, `FDRData` y `version.plist` en EFI. Se creó y verificó localmente otro respaldo EFI con SHA256 y acceso restringido a root. No consta que se haya completado la copia cifrada fuera del disco: hazla antes de modificar particiones. Un arranque en frío confirmó la persistencia. Ante fallos consulta el procedimiento de recuperación original, sin improvisar reinicios del T1 ni borrar datos.

## 2. Actualización de Kubuntu y Wi-Fi

Se actualizó desde la terminal gráfica local, no por SSH. Usa el mecanismo de actualización de distribución soportado, con respaldo previo. Verifica `uname -r`, `systemctl --version`, `cat /etc/os-release` y `lsusb`. El port utilizado requiere systemd >=256.

En 24.04 funcionaba `sudo iwconfig wlp3s0 txpower 10dBm`. En 26.04 funcionó:

```bash
sudo iw dev wlp3s0 set txpower fixed 1000
```

La cifra está en mBm (1000 = 10 dBm); identifica tu interfaz con `iw dev`. Es una solución específica de esta máquina. Un servicio anterior se ejecutaba demasiado temprano y fallaba con error -5. Se sustituyó por un servicio oneshot y temporizador. Configuración reconstruida a partir del procedimiento, no exportación literal de los archivos:

```ini
# /etc/systemd/system/wifi-txpower.service
[Unit]
Description=Set Wi-Fi transmit power
After=NetworkManager.service
[Service]
Type=oneshot
ExecStart=/usr/sbin/iw dev wlp3s0 set txpower fixed 1000
TimeoutStartSec=10
```

```ini
# /etc/systemd/system/wifi-txpower.timer
[Unit]
Description=Retry Wi-Fi transmit power setting
[Timer]
OnBootSec=5s
OnUnitInactiveSec=10s
AccuracySec=1s
[Install]
WantedBy=timers.target
```

Deshabilita previamente el servicio anterior si estaba habilitado al arranque. Después ejecuta `sudo systemctl daemon-reload` y `sudo systemctl enable --now wifi-txpower.timer`. Comprueba `iw dev wlp3s0 info` y la conexión. El temporizador de diez segundos es provisional: no se probó una alternativa basada en eventos. Hubo descargas interrumpidas más adelante, pero no se determinó su causa.

## 3. Compilar T1Bridge para Ubuntu sin integración GNOME

Proyectos: [T1Bridge](https://github.com/standardagents/t1bridge) y [empaquetado comunitario Ubuntu](https://github.com/nonderbe/t1bridge-ubuntu). No instales directamente los paquetes de Arch en Ubuntu. Revisa requisitos y scripts de la revisión seleccionada. La estructura local utilizada fue:

```bash
cd ~/mac-t1
git clone https://github.com/standardagents/t1bridge
git clone https://github.com/nonderbe/t1bridge-ubuntu
cd t1bridge
git checkout v0.1.12
```

Se compilaron previamente ocho ejecutables Rust en modo release con `cargo --locked`, cuatro trabajos y las características de servicio para Touch Bar hardware, relay Keybag y broker. La receta completa de empaquetado está en el script del port; la compilación separada fue una comprobación. Consulta la convención de rutas del port (se usaron repositorios hermanos). Como no había cámara, la compilación del paquete se hizo así:

```bash
cd ~/mac-t1/t1bridge-ubuntu
CAMERA=0 ./build-deb.sh
sudo apt install --no-remove ./out/t1bridge-ubuntu_0.1.12-1_amd64.deb
sudo usermod -aG t1bridge "$USER"
sudo systemctl enable t1-touchbar-hw.service
sudo systemctl --global enable t1-touchbar.service
```

Se evitó `t1-switch.sh install` porque incluía ajustes GNOME/GDM y pasos de autenticación que no interesaban en KDE. El DEB instaló los módulos DKMS `t1_cfgsel`, `appletbdrm`, `apple_t1_ncm`, `apple_t1_socw` y actualizó initramfs. Cierra sesión o reinicia para adquirir el nuevo grupo. Comprueba `dkms status` y `sudo t1bridge status`.

### Conflicto crítico: usbmuxd desconfigura el USB del T1

En el primer arranque la Touch Bar permaneció apagada y systemd esperó 90 segundos por su dispositivo DRM. El T1 aparecía por USB pero sin configuración activa. La inspección mostró que `39-usbmuxd.rules` incluía una coincidencia `5ac/8600/*` que establecía `bConfigurationValue=0`.

Comprueba antes de intervenir (no apliques si la regla ha cambiado o el T1 funciona):

```bash
grep -n '8600' /usr/lib/udev/rules.d/39-usbmuxd.rules
lsusb -d 05ac:8600
```

La solución consistió en copiar la regla del proveedor a `/etc` eliminando únicamente la coincidencia conflictiva. Si ya existe una regla local, respáldala y combina los cambios. Revisa la diferencia:

```bash
sed 's#|5ac/8600/\*##g' /usr/lib/udev/rules.d/39-usbmuxd.rules > /tmp/39-usbmuxd.rules.review
diff -u /usr/lib/udev/rules.d/39-usbmuxd.rules /tmp/39-usbmuxd.rules.review
# Solo después de confirmar la eliminación deseada:
sudo install -m 644 /tmp/39-usbmuxd.rules.review /etc/udev/rules.d/39-usbmuxd.rules
sudo udevadm control --reload-rules
```

En nuestra máquina el T1 estaba en `1-3`. **Identifica tu propia ruta USB y verifica `idVendor=05ac` e `idProduct=8600` antes de escribir.** Con el dispositivo inactivo, se seleccionó configuración 2:

```bash
cat /sys/bus/usb/devices/1-3/{idVendor,idProduct,bConfigurationValue}
# Solo si coinciden los identificadores y la ruta:
echo 2 | sudo tee /sys/bus/usb/devices/1-3/bConfigurationValue
```

La Touch Bar se encendió inmediatamente y persistió tras apagado. Los controles de volumen y luz del teclado funcionaron en KDE sin proveedor GNOME. La regla local oculta futuras actualizaciones de la regla del proveedor: revísala al actualizar usbmuxd y retírala si el conflicto se resuelve (solo si se creó exclusivamente para esta corrección). No escribas en sysfs durante una operación biométrica.

## 4. Audio interno (independiente del T1)

ALSA/PipeWire detectaba el audio analógico Intel HDA CS8409, pero los altavoces estaban mudos. El dispositivo AMD HDMI es independiente. [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro), commit `1931615`, recuperó el audio. Utiliza fuentes correspondientes al kernel exacto y revisa el procedimiento original. En ese momento estaba disponible:

```bash
sudo apt install linux-source-7.0.0=7.0.0-44.44
cd ~/mac-t1
git clone https://github.com/davidjo/snd_hda_macbookpro
cd snd_hda_macbookpro
git checkout 1931615
./install.cirrus.driver.sh -k "$(uname -r)" --dkms
make -j4 KERNELRELEASE="$(uname -r)"
```

El archivo fuente estaba accesible mediante `/usr/src/linux-source-7.0.0.tar.bz2`. Revisa el script y la aplicación de parches (algunos hunks se aplicaron con desplazamientos/fuzz), y confirma el vermagic del módulo. Se registró manualmente en DKMS:

```bash
# Detenerse si el destino ya existe; inspeccionar en lugar de combinar.
sudo cp -a . /usr/src/snd_hda_macbookpro-0.1
sudo chown -R root:root /usr/src/snd_hda_macbookpro-0.1
sudo dkms add -m snd_hda_macbookpro -v 0.1
sudo dkms build -m snd_hda_macbookpro -v 0.1 -k "$(uname -r)"
sudo dkms install -m snd_hda_macbookpro -v 0.1 -k "$(uname -r)"
sudo update-initramfs -u -k "$(uname -r)"
```

La corrección de propietario es una mejora recomendada, no una acción registrada en la sesión original. Reinicia, prueba los altavoces a bajo volumen y después graba una muestra (`pw-record /tmp/mic-test.wav`, Ctrl+C, `pw-play /tmp/mic-test.wav`). Ambos funcionaron. El módulo se instaló solo para `7.0.0-44-generic`; el kernel alternativo `7.0.0-38-generic` conservó el controlador original. Las futuras compilaciones DKMS y sus fuentes correspondientes requieren comprobación. Conserva el kernel alternativo.

## 5. Touch ID: datos de la máquina y paquetes biométricos

Inicia la importación automática y revisa el resultado, sin divulgar el contenido de los archivos:

```bash
sudo systemctl start t1bridge-import.service
sudo systemctl status t1bridge-import.service --no-pager
sudo ls -lh /var/lib/t1bridge/machine-data/
sudo t1bridge status
```

Se importó correctamente `calibration.fscl` (57 KB, acceso root). El estado inicial `keybag: not-enrolled` era esperable. No inicies manualmente el relay de un Keybag existente antes del registro.

Las versiones de fuentes coincidían con las instaladas en Ubuntu:

```bash
cd ~/mac-t1/t1bridge-ubuntu
export LIBFPRINT_VERSION='1:1.95.1+tod1-0ubuntu2'
export FPRINTD_VERSION='1.94.5-4'
sudo apt install devscripts dpkg-dev
./build-fprint.sh --fetch-only
sudo apt -o Acquire::ForceIPv4=true -o Acquire::Retries=5 build-dep \
  ./out/fprint/src/libfprint-*/ ./out/fprint/src/fprintd-*/
DEB_BUILD_OPTIONS=parallel=4 ./build-fprint.sh
```

En otro entorno usa las versiones correspondientes, no necesariamente estas. Revisa los parches comunitarios porque modifican software de autenticación. El script omite pruebas de paquetes por defecto y una compilación exitosa no equivale a una auditoría. El script recrea su directorio de fuentes. Se observó una descarga de Launchpad estancada con `curl -fsSLO`; se añadió IPv4, límites de conexión/tiempo, reintentos y progreso visible:

```bash
cp build-fprint.sh build-fprint.sh.bak
sed -i 's/curl -fsSLO/curl -4 --connect-timeout 15 --max-time 120 --retry 5 --retry-delay 3 -fLO/g' build-fprint.sh
```

Comprueba la diferencia; el límite puede ser corto para redes lentas. La compilación terminó y generó diez DEB. Solo se necesitaron seis correspondientes a paquetes instalados.

### Autenticidad de las fuentes y respaldo

`dpkg-source` advirtió que no disponía de la clave del firmante. En vez de desactivar verificaciones, se habilitó `deb-src` junto a `deb` en las secciones deb822 existentes de Ubuntu (respaldando la configuración), se actualizó APT y se compararon `Checksums-Sha256` de las versiones exactas en `apt-cache showsrc libfprint` y `apt-cache showsrc fprintd` con `sha256sum out/fprint/src/dl-{libfprint,fprintd}/*`. Coincidieron los seis archivos, registrados en [source-checksums.sha256](source-checksums.sha256). Esto verifica las fuentes originales frente a los índices autenticados, no la confiabilidad de parches externos ni del binario final.

Respalda los paquetes originales antes de instalar los nuevos:

```bash
mkdir -p ~/respaldo-mac/fprint-original
cd ~/respaldo-mac/fprint-original
for p in libfprint-2-2 libfprint-2-tod1 fprintd libpam-fprintd gir1.2-fprint-2.0 libfprint-2-dev; do
  v=$(dpkg-query -W -f='${Version}' "$p" 2>/dev/null)
  [ -z "$v" ] || apt-get -o Acquire::ForceIPv4=true download "$p=$v"
done
```

Se respaldaron seis paquetes (532 KB en total). Comprueba `sudo grep -n pam_fprintd /etc/pam.d/common-auth`; no debe haber entrada activa para la configuración descrita. Simula la instalación:

```bash
cd ~/mac-t1/t1bridge-ubuntu
sudo apt install --simulate --no-remove \
 ./out/fprint/libfprint-2-2_*_amd64.deb \
 ./out/fprint/libfprint-2-tod1_*_amd64.deb \
 ./out/fprint/fprintd_*_amd64.deb \
 ./out/fprint/libpam-fprintd_*_amd64.deb \
 ./out/fprint/gir1.2-fprint-2.0_*_amd64.deb \
 ./out/fprint/libfprint-2-dev_*_amd64.deb
```

Solo si la simulación selecciona los seis paquetes correspondientes sin eliminaciones inesperadas, repite sin `--simulate`. APT informó que `_apt` no podía leer los DEB locales y los leyó como root; no fue un fallo fatal. No amplíes los permisos del directorio personal. Comprueba versiones con `dpkg -l | grep -E 'libfprint|fprintd|gir1.2-fprint'`.

```bash
sudo systemctl enable --now t1-touchid-auth.socket t1bridge-fingerprint.socket
sudo systemctl restart fprintd.service
sudo t1bridge status
sudo grep -n pam_fprintd /etc/pam.d/common-auth
```

Apareció `broker: ready` y `fprintd-list` encontró un dispositivo Apple Touch ID. Por SSH Polkit denegó la autorización, pero la sesión gráfica de KDE sí permitió autorizar.

### Error de registro y solución comprobada

Desde Konsole local, como usuario normal:

```bash
fprintd-enroll -f right-index-finger
```

El primer intento devolvió error desconocido después de la autorización. El registro del servicio decía:

```text
t1bridge keybag: prepare device keybag failed
Device reported an error during enroll: fingerprint operation failed
```

Persistían `keybag: not-enrolled` y `broker: ready`. El relay de Keybag existente omitió su inicio porque faltaba `keybag.state`. El broker activado por socket terminó normalmente tras su tiempo de inactividad. No se borró firmware ni calibración. La intervención exitosa fue:

```bash
sudo systemctl restart t1-touchid-auth.service
sudo systemctl restart fprintd.service
```

Un nuevo intento local permitió capturar muestras y completar el registro (más de diez pases en este caso). Levanta y reposiciona el dedo hasta `enroll-completed`. El índice derecho quedó registrado, pero devolvió `verify-no-match`. Se probó otro dedo:

```bash
fprintd-enroll -f left-index-finger
fprintd-list "$USER"
fprintd-verify -f left-index-finger
```

Resultado observado: `verify-match`. El reinicio de servicios es una solución comprobada en esta máquina, no una demostración de la causa interna del fallo. Si vuelve a fallar, inspecciona journal y documentación original; no reinicies reiteradamente el Secure Enclave ni elimines estado. `xart-admission: diagnostics unavailable` permaneció sin impedir el resultado. UFW estaba inactivo; no se desactivó ningún cortafuegos para la prueba. Si tu cortafuegos está activo, consulta las reglas limitadas al enlace privado T1 que recomienda el proyecto original; no lo desactives.

## 6. Validación final

Después del apagado y encendido completos, SSH, Wi-Fi y audio funcionaban. `fprintd-verify -f left-index-finger` desde Konsole local volvió a producir coincidencia. Estado registrado:

```text
usb-configuration: selected
drm: ready
ncm: ready
xart: ready
xart-admission: diagnostics unavailable
keybag: ready
broker: ready
touchbar: ready
```

`systemd-analyze`: kernel 1,980 s + espacio de usuario 11,170 s = 13,150 s; objetivo gráfico alcanzado a los 10,055 s del espacio de usuario. No incluye necesariamente todo el tiempo del firmware/cargador. `t1bridge-keybag.service` 3,938 s; `t1-ncm-ready@eth0.service` 2,006 s; `NetworkManager-wait-online.service` 1,574 s. Los servicios pueden solaparse: no se suman sus tiempos.

No se modificó PAM. Para un equipo de entretenimiento no se consideró necesario integrar el lector con sudo o KDE. Se puede gestionar y probar Touch ID con fprintd sin cambiar el inicio de sesión.

## 7. Mantenimiento y reversión (no probados)

Conserva los respaldos EFI cifrados fuera del equipo, los DEB originales, el kernel alternativo y acceso por contraseña. Revisa DKMS y T1Bridge antes y después de actualizar el núcleo. Para revertir paquetes biométricos, simula primero `sudo apt install --simulate --allow-downgrades --no-remove ~/respaldo-mac/fprint-original/*.deb`; detente ante dependencias inesperadas. Si es correcto, detén los consumidores de huellas, deshabilita los dos sockets biométricos T1 e instala el conjunto original sin `--simulate`. Revisa PAM después. Esto no borra huellas del dispositivo: no elimines el estado sin motivo. Revertir audio o reglas udev requiere identificar los archivos originales; no se proporciona un script destructivo de reversión.

[collect-versions.sh](collect-versions.sh) es una herramienta de consulta para completar revisiones Git y datos de versiones. Ejecútala en la máquina real y revisa la salida antes de publicarla. No recopila datos privados de calibración o firmware ni identificadores individuales del hardware.

## Créditos y referencias

- [niconistal/t1-revive](https://github.com/niconistal/t1-revive): recuperación del firmware T1 desde Linux y regeneración EFI específica de la máquina.
- [standardagents/t1bridge](https://github.com/standardagents/t1bridge): servicios de hardware T1 y lector de huellas; [documentación de configuración](https://github.com/standardagents/t1bridge/blob/main/docs/setup.md).
- [nonderbe/t1bridge-ubuntu](https://github.com/nonderbe/t1bridge-ubuntu): empaquetado comunitario Ubuntu e integración libfprint/fprintd; [informe del port](https://github.com/standardagents/t1bridge/issues/62).
- [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro): controlador de audio CS8409.

Nuestra contribución es de integración y validación de hardware, no autoría de los controladores. Documentación original consultada el 1 de diciembre de 2026. Queda pendiente registrar revisiones Git locales exactas. Cada proyecto conserva su licencia; aquí no se redistribuyen firmware Apple, parches de terceros ni binarios.
