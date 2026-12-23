; Derechos de autor © 2026 Personalizados López Venegas.
; SPDX-License-Identifier: GPL-2.0-only
INCLUDE Common.inc

EXTERN GetLocalTime:PROC, GetFullPathNameW:PROC, GetFileAttributesW:PROC
EXTERN CreateFileW:PROC, WriteFile:PROC, CloseHandle:PROC, MoveFileW:PROC, DeleteFileW:PROC
EXTERN MultiByteToWideChar:PROC, lstrcpyW:PROC, _wcsicmp:PROC, wcsrchr:PROC
EXTERN CoCreateGuid:PROC, StringFromGUID2:PROC, ShellExecuteW:PROC
EXTERN GdiplusStartup:PROC, GdiplusShutdown:PROC, GdipDisposeImage:PROC
EXTERN GdipLoadImageFromFile:PROC, GdipImageForceValidation:PROC
EXTERN GdipGetImageWidth:PROC, GdipGetImageHeight:PROC
EXTERN GdipGetImageHorizontalResolution:PROC, GdipGetImageVerticalResolution:PROC
EXTERN GdipCreateBitmapFromScan0:PROC, GdipBitmapSetResolution:PROC, GdipSaveImageToFile:PROC
EXTERN sprintf:PROC, calloc:PROC, free:PROC
EXTERN Say:PROC, ErrorLine:PROC, PrintPath:PROC

PUBLIC PrepareOutput, SaveScan, OpenResult

.const
Wide extJpg, <.jpg>
Wide extJpeg, <.jpeg>
Wide extRgb, <.rgb>
Wide extPng, <.png>
Wide extBin, <.bin>
Wide extTmp, <.tmp>
defaultFormat DB 'ScanNCut-%udpi-%04u%02u%02u-%02u%02u%02u-%03u', 0
jpegInfo DB 'JPEG de %u × %u píxeles. DPI del archivo %g × %g.', 0
pngInfo DB 'PNG de %u × %u píxeles guardado en ', 0
savedOriginal DB 'Datos originales guardados en ', 0
errJpegHeader DB 'La respuesta no empieza con un encabezado JPEG. Datos guardados en ', 0
errJpeg DB 'GDI+ no pudo interpretar el JPEG guardado.', 0
errRgb DB 'Los bytes recibidos no forman filas RGB completas. El archivo RGB se guardó.', 0
errPng DB 'No se pudo generar el PNG. El archivo RGB se guardó.', 0
errGdi DB 'Windows no pudo iniciar GDI+.', 0
errTemp DB 'No se pudo crear un archivo temporal en ', 0
errSave DB 'No se pudo guardar ', 0
errExists DB 'Ya existe ', 0
errFolder DB 'Crea primero la carpeta ', 0
errPath DB 'La ruta de --salida es inválida o demasiado larga.', 0
errJpgExtension DB 'La extensión de --salida debe ser .jpg o .jpeg para el formato JPEG.', 0
errRgbExtension DB 'La extensión de --salida debe ser .rgb para el formato RGB.', 0
errViewer DB 'Windows no pudo abrir el visor para ', 0
ALIGN 8
gdiInput DD 1, 0
         DQ 0
         DD 0, 0
pngEncoder DD 557CF406h
           DW 1A04h, 11D3h
           DB 9Ah, 73h, 0, 0, 0F8h, 1Eh, 0F3h, 2Eh

.data?
outputPath DW WideCapacity DUP (?)
previewPath DW WideCapacity DUP (?)
folderPath DW WideCapacity DUP (?)
tempPath DW WideCapacity DUP (?)
defaultPath DW 96 DUP (?)
infoBuffer DB 192 DUP (?)
folderBytes DQ ?
extensionBytes DQ ?
rgbOutput DD ?

.code
; ECX contiene los DPI solicitados. RAX apunta al nombre generado sin extensión.
EnterFrame DefaultName, 88h
    mov [rsp+58h], ecx
    lea rcx, [rsp+60h]           ; SYSTEMTIME
    call GetLocalTime
    lea rcx, infoBuffer
    lea rdx, defaultFormat
    mov r8d, [rsp+58h]
    movzx r9d, WORD PTR [rsp+60h] ; año
    movzx eax, WORD PTR [rsp+62h] ; mes
    mov [rsp+20h], rax
    movzx eax, WORD PTR [rsp+66h] ; día
    mov [rsp+28h], rax
    movzx eax, WORD PTR [rsp+68h] ; hora
    mov [rsp+30h], rax
    movzx eax, WORD PTR [rsp+6Ah] ; minuto
    mov [rsp+38h], rax
    movzx eax, WORD PTR [rsp+6Ch] ; segundo
    mov [rsp+40h], rax
    movzx eax, WORD PTR [rsp+6Eh] ; milisegundos
    mov [rsp+48h], rax
    call sprintf
    mov ecx, 65001
    xor edx, edx
    lea r8, infoBuffer
    mov r9d, -1
    lea rax, defaultPath
    mov [rsp+20h], rax
    mov QWORD PTR [rsp+28h], LENGTHOF defaultPath
    call MultiByteToWideChar
    lea rax, defaultPath
LeaveFrame DefaultName, 88h

EnterFrame RequireNewFile, 38h
    mov [rsp+20h], rcx
    call GetFileAttributesW
    cmp eax, -1
    je available
    lea rcx, errExists
    mov rdx, [rsp+20h]
    mov r8d, StdErr
    call PrintPath
    jmp done
available:
    mov eax, 1
done:
LeaveFrame RequireNewFile, 38h

; RCX apunta al nombre UTF-16 opcional, EDX contiene los DPI y R8D es distinto de cero para RGB.
EnterFrame PrepareOutput, 58h
    mov rgbOutput, r8d
    test rcx, rcx
    jnz resolve
    mov ecx, edx
    call DefaultName
    mov rcx, rax
resolve:
    mov edx, WideCapacity - 48    ; espacio para otra extensión o el nombre temporal
    lea r8, outputPath
    lea r9, [rsp+30h]            ; último componente de la ruta
    mov QWORD PTR [r9], 0
    call GetFullPathNameW
    test eax, eax
    jz invalidPath
    cmp eax, WideCapacity - 48
    jae invalidPath
    mov rcx, [rsp+30h]
    test rcx, rcx
    jz invalidPath
    cmp WORD PTR [rcx], 0
    je invalidPath
    lea rdx, outputPath
    sub rcx, rdx
    mov folderBytes, rcx
    lea rcx, folderPath
    call lstrcpyW
    mov rax, folderBytes
    lea rcx, folderPath
    mov WORD PTR [rcx+rax], 0
    call GetFileAttributesW
    cmp eax, -1
    je missingFolder
    test eax, 10h                 ; FILE_ATTRIBUTE_DIRECTORY
    jz missingFolder
    mov rcx, [rsp+30h]
    mov edx, '.'
    call wcsrchr
    test rax, rax
    jz appendExtension
    cmp WORD PTR [rax+2], 0
    je appendExtension
    mov [rsp+38h], rax             ; extensión dentro de outputPath
    mov rcx, rax
    cmp DWORD PTR rgbOutput, 0
    je checkJpg
    lea rdx, extRgb
    call _wcsicmp
    test eax, eax
    jz pathsReady
    lea rcx, errRgbExtension
    call ErrorLine
    jmp done
checkJpg:
    lea rdx, extJpg
    call _wcsicmp
    test eax, eax
    jz pathsReady
    mov rcx, [rsp+38h]
    lea rdx, extJpeg
    call _wcsicmp
    test eax, eax
    jz pathsReady
    lea rcx, errJpgExtension
    call ErrorLine
    jmp done
appendExtension:
    lea rcx, outputPath
    mov edx, 0
    call wcsrchr
    mov [rsp+38h], rax
    mov rcx, rax
    lea rdx, extJpg
    lea r8, extRgb
    cmp DWORD PTR rgbOutput, 0
    cmovne rdx, r8
    call lstrcpyW
pathsReady:
    mov rax, [rsp+38h]
    lea rcx, outputPath
    sub rax, rcx
    mov extensionBytes, rax
    call RequireNewFile
    test eax, eax
    jz done
    lea rcx, previewPath
    lea rdx, outputPath
    call lstrcpyW
    cmp DWORD PTR rgbOutput, 0
    je ready
    lea rcx, previewPath
    add rcx, extensionBytes
    lea rdx, extPng
    call lstrcpyW
    lea rcx, previewPath
    call RequireNewFile
    jmp done
ready:
    mov eax, 1
    jmp done
invalidPath:
    lea rcx, errPath
    call ErrorLine
    jmp done
missingFolder:
    lea rcx, errFolder
    lea rdx, folderPath
    mov r8d, StdErr
    call PrintPath
done:
LeaveFrame PrepareOutput, 58h

; Crea un archivo temporal en el directorio de destino. MoveFileW lo publica
; sin sobrescribir un archivo que aparezca durante el escaneo.
EnterFrame CreateTempFile, 68h
    lea rcx, [rsp+40h]            ; GUID
    call CoCreateGuid
    test eax, eax
    js failed
    lea rcx, tempPath
    lea rdx, folderPath
    call lstrcpyW
    lea rcx, [rsp+40h]
    lea rdx, tempPath
    add rdx, folderBytes
    mov r8d, 39
    call StringFromGUID2
    test eax, eax
    jz failed
    lea rcx, tempPath+76          ; el GUID ocupa 38 caracteres sin contar el NUL
    add rcx, folderBytes
    lea rdx, extTmp
    call lstrcpyW
    lea rcx, tempPath
    mov edx, 40000000h            ; GENERIC_WRITE
    xor r8d, r8d
    xor r9d, r9d
    mov QWORD PTR [rsp+20h], 1    ; CREATE_NEW
    mov QWORD PTR [rsp+28h], 80h  ; FILE_ATTRIBUTE_NORMAL
    mov QWORD PTR [rsp+30h], 0
    call CreateFileW
    cmp rax, -1
    jne done
failed:
    lea rcx, errTemp
    lea rdx, folderPath
    mov r8d, StdErr
    call PrintPath
    mov rax, -1
done:
LeaveFrame CreateTempFile, 68h

; RCX apunta a la ruta de destino. MoveFileW falla si el archivo ya existe.
EnterFrame CommitTempFile, 38h
    mov [rsp+20h], rcx
    mov rdx, rcx
    lea rcx, tempPath
    call MoveFileW
    test eax, eax
    jnz done
    lea rcx, tempPath
    call DeleteFileW
    lea rcx, errSave
    mov rdx, [rsp+20h]
    mov r8d, StdErr
    call PrintPath
done:
LeaveFrame CommitTempFile, 38h

; RCX apunta a los datos, EDX contiene su longitud y R8 apunta a la ruta de destino.
EnterFrame SaveRaw, 68h
    mov [rsp+30h], rcx
    mov [rsp+38h], edx
    mov [rsp+40h], r8
    call CreateTempFile
    cmp rax, -1
    je failed
    mov [rsp+48h], rax
    mov rcx, rax
    mov rdx, [rsp+30h]
    mov r8d, [rsp+38h]
    lea r9, [rsp+50h]
    mov QWORD PTR [rsp+20h], 0
    call WriteFile
    mov [rsp+54h], eax
    mov rcx, [rsp+48h]
    call CloseHandle
    test eax, eax
    jz removeTemp
    cmp DWORD PTR [rsp+54h], 0
    je removeTemp
    mov eax, [rsp+50h]
    cmp eax, [rsp+38h]
    jne removeTemp
    mov rcx, [rsp+40h]
    call CommitTempFile
    jmp done
removeTemp:
    lea rcx, tempPath
    call DeleteFileW
    lea rcx, errSave
    mov rdx, [rsp+40h]
    mov r8d, StdErr
    call PrintPath
failed:
    xor eax, eax
done:
LeaveFrame SaveRaw, 68h

EnterFrame ReportJpeg, 78h
    lea rcx, [rsp+38h]            ; identificador de sesión de GDI+
    lea rdx, gdiInput
    xor r8d, r8d
    call GdiplusStartup
    test eax, eax
    jnz gdiFailed
    mov DWORD PTR [rsp+58h], 0    ; resultado
    lea rcx, outputPath
    lea rdx, [rsp+40h]            ; GpImage*
    call GdipLoadImageFromFile
    test eax, eax
    jnz jpegFailed
    mov rcx, [rsp+40h]
    call GdipImageForceValidation
    test eax, eax
    jnz dispose
    mov rcx, [rsp+40h]
    lea rdx, [rsp+48h]            ; ancho
    call GdipGetImageWidth
    test eax, eax
    jnz dispose
    mov rcx, [rsp+40h]
    lea rdx, [rsp+4Ch]            ; alto
    call GdipGetImageHeight
    test eax, eax
    jnz dispose
    mov rcx, [rsp+40h]
    lea rdx, [rsp+50h]            ; DPI horizontal (REAL)
    call GdipGetImageHorizontalResolution
    test eax, eax
    jnz dispose
    mov rcx, [rsp+40h]
    lea rdx, [rsp+54h]            ; DPI vertical (REAL)
    call GdipGetImageVerticalResolution
    test eax, eax
    jnz dispose
    cvtss2sd xmm0, DWORD PTR [rsp+50h]
    movsd QWORD PTR [rsp+20h], xmm0 ; double en la lista variable (quinto argumento)
    cvtss2sd xmm0, DWORD PTR [rsp+54h]
    movsd QWORD PTR [rsp+28h], xmm0
    lea rcx, infoBuffer
    lea rdx, jpegInfo
    mov r8d, [rsp+48h]
    mov r9d, [rsp+4Ch]
    call sprintf
    lea rcx, infoBuffer
    call Say
    mov DWORD PTR [rsp+58h], 1
dispose:
    mov rcx, [rsp+40h]
    call GdipDisposeImage
    cmp DWORD PTR [rsp+58h], 0
    jne shutdown
jpegFailed:
    lea rcx, errJpeg
    call ErrorLine
shutdown:
    mov rcx, [rsp+38h]
    call GdiplusShutdown
    mov eax, [rsp+58h]
    jmp done
gdiFailed:
    lea rcx, errGdi
    call ErrorLine
done:
LeaveFrame ReportJpeg, 78h

; RCX apunta al RGB por planos, RDX al destino entrelazado, R8D contiene el ancho y R9D las filas.
; GDI+ recibe BGR con filas cuya longitud es múltiplo de 4 bytes.
InterleaveRgb PROC FRAME
    push rbx
    .pushreg rbx
    push rdi
    .pushreg rdi
    push rsi
    .pushreg rsi
    .endprolog
    mov rsi, rcx
    mov rdi, rdx
    mov eax, r8d
    imul eax, r9d
    lea r10, [rcx+rax]           ; inicio del plano verde
    lea rcx, [r10+rax]           ; inicio del plano azul
    lea r11d, [r8+r8*2]
    neg r11d
    and r11d, 3                  ; relleno de cada fila
    xor ebx, ebx
nextRow:
    mov edx, r8d
nextPixel:
    mov al, [rcx+rbx]
    mov [rdi], al
    mov al, [r10+rbx]
    mov [rdi+1], al
    mov al, [rsi+rbx]
    mov [rdi+2], al
    inc rbx
    add rdi, 3
    dec edx
    jnz nextPixel
    add rdi, r11
    dec r9d
    jnz nextRow
    pop rsi
    pop rdi
    pop rbx
    ret
InterleaveRgb ENDP

; RCX apunta a los datos por planos, EDX contiene su longitud, R8D el ancho y R9D los DPI.
EnterFrame SaveRgbPng, 88h
    mov [rsp+40h], rcx
    mov [rsp+48h], r8d
    mov [rsp+4Ch], r9d
    mov DWORD PTR [rsp+54h], 0    ; resultado
    lea ecx, [r8+r8*2]           ; ancho multiplicado por 3, ya validado al leer las opciones
    mov eax, edx
    xor edx, edx
    div ecx
    test eax, eax
    jz invalidRows
    test edx, edx
    jnz invalidRows
    mov [rsp+50h], eax            ; filas
    add ecx, 3
    and ecx, -4
    mov [rsp+58h], ecx            ; longitud de una fila con relleno
    mov edx, ecx
    mov ecx, eax
    call calloc
    mov [rsp+60h], rax            ; búfer de píxeles BGR para GDI+
    test rax, rax
    jz pngFailed
    mov rcx, [rsp+40h]
    mov rdx, rax
    mov r8d, [rsp+48h]
    mov r9d, [rsp+50h]
    call InterleaveRgb
    lea rcx, [rsp+68h]
    lea rdx, gdiInput
    xor r8d, r8d
    call GdiplusStartup
    test eax, eax
    jnz releasePixels
    mov ecx, [rsp+48h]
    mov edx, [rsp+50h]
    mov r8d, [rsp+58h]
    mov r9d, 21808h              ; PixelFormat24bppRGB
    mov rax, [rsp+60h]
    mov [rsp+20h], rax
    lea rax, [rsp+70h]
    mov [rsp+28h], rax
    call GdipCreateBitmapFromScan0
    test eax, eax
    jnz shutdown
    mov rcx, [rsp+70h]
    cvtsi2ss xmm1, DWORD PTR [rsp+4Ch]
    movaps xmm2, xmm1
    call GdipBitmapSetResolution
    test eax, eax
    jnz dispose
    call CreateTempFile
    cmp rax, -1
    je dispose
    mov rcx, rax
    call CloseHandle
    test eax, eax
    jz removeTemp
    mov rcx, [rsp+70h]
    lea rdx, tempPath
    lea r8, pngEncoder
    xor r9d, r9d
    call GdipSaveImageToFile
    test eax, eax
    jnz removeTemp
    lea rcx, previewPath
    call CommitTempFile
    test eax, eax
    jz dispose
    lea rcx, infoBuffer
    lea rdx, pngInfo
    mov r8d, [rsp+48h]
    mov r9d, [rsp+50h]
    call sprintf
    lea rcx, infoBuffer
    lea rdx, previewPath
    mov r8d, StdOut
    call PrintPath
    mov DWORD PTR [rsp+54h], 1
    jmp dispose
removeTemp:
    lea rcx, tempPath
    call DeleteFileW
dispose:
    mov rcx, [rsp+70h]
    call GdipDisposeImage
shutdown:
    mov rcx, [rsp+68h]
    call GdiplusShutdown
releasePixels:
    mov rcx, [rsp+60h]
    call free
    mov eax, [rsp+54h]
    test eax, eax
    jnz done
pngFailed:
    lea rcx, errPng
    call ErrorLine
    jmp done
invalidRows:
    lea rcx, errRgb
    call ErrorLine
done:
LeaveFrame SaveRgbPng, 88h

; RCX apunta a los datos, EDX contiene la cantidad de bytes, R8D el ancho y R9D los DPI.
EnterFrame SaveScan, 58h
    mov [rsp+30h], rcx
    mov [rsp+38h], edx
    mov [rsp+3Ch], r8d
    mov [rsp+40h], r9d
    cmp DWORD PTR rgbOutput, 0
    jne saveOriginal
    cmp edx, 2
    jb unexpected
    cmp WORD PTR [rcx], 0D8FFh
    jne unexpected
saveOriginal:
    lea r8, outputPath
    call SaveRaw
    test eax, eax
    jz done
    lea rcx, savedOriginal
    lea rdx, outputPath
    mov r8d, StdOut
    call PrintPath
    cmp DWORD PTR rgbOutput, 0
    jne rgbPreview
    call ReportJpeg
    jmp done
rgbPreview:
    mov rcx, [rsp+30h]
    mov edx, [rsp+38h]
    mov r8d, [rsp+3Ch]
    mov r9d, [rsp+40h]
    call SaveRgbPng
    jmp done
unexpected:
    lea rcx, outputPath
    add rcx, extensionBytes
    lea rdx, extBin
    call lstrcpyW
    mov rcx, [rsp+30h]
    mov edx, [rsp+38h]
    lea r8, outputPath
    call SaveRaw
    test eax, eax
    jz done
    lea rcx, errJpegHeader
    lea rdx, outputPath
    mov r8d, StdErr
    call PrintPath
done:
LeaveFrame SaveScan, 58h

EnterFrame OpenResult, 38h
    xor ecx, ecx
    xor edx, edx
    lea r8, previewPath
    xor r9d, r9d
    mov QWORD PTR [rsp+20h], 0
    mov QWORD PTR [rsp+28h], 1    ; SW_SHOWNORMAL
    call ShellExecuteW
    cmp rax, 32
    jbe failed
    mov eax, 1
    jmp done
failed:
    lea rcx, errViewer
    lea rdx, previewPath
    mov r8d, StdErr
    call PrintPath
done:
LeaveFrame OpenResult, 38h

END
