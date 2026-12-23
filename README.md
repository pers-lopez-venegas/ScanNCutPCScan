# ScanNCutPCScan 1.0.0

Herramienta de terminal en ensamblador x86-64 (MASM) para capturar por USB con Brother ScanNCut en Windows. Guarda el JPEG que entrega la máquina o los datos RGB originales con una vista PNG.

Desarrollado por **Personalizados Lopez Venegas**.

## Compilación

Instala las herramientas de compilación MSVC para x64 y el SDK de Windows. Desde la raíz del repositorio, ejecuta el siguiente comando en PowerShell.

```powershell
.\Build-Native.ps1
```

El resultado queda en `bin\x64\Native\ScanNCutPCScan.exe`.

## Uso

Consulta la ayuda y verifica la conexión por cable.

```powershell
.\bin\x64\Native\ScanNCutPCScan.exe --ayuda
.\bin\x64\Native\ScanNCutPCScan.exe --detectar
```

Para la SDX125 con tapete de 12 × 12 pulgadas, este comando solicita una pasada en RGB a 200 dpi.

```powershell
.\bin\x64\Native\ScanNCutPCScan.exe --dpi 200 --x 23 --y 514 --ancho 2336 --alto 2353 --sesgo ON --formato RGB --salida tapete.rgb
```

Carga el tapete y deja la máquina en Inicio antes de capturar. Añade `--solo-comando` para ver el comando BCCL sin abrir el dispositivo.

## Licencia

[GNU General Public License, versión 2](LICENSE) (`GPL-2.0-only`).
