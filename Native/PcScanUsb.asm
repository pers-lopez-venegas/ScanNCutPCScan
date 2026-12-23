; Derechos de autor © 2026 Personalizados López Venegas.
; SPDX-License-Identifier: GPL-2.0-only
INCLUDE Common.inc

EXTERN SetupDiGetClassDevsW:PROC, SetupDiEnumDeviceInterfaces:PROC
EXTERN SetupDiGetDeviceInterfaceDetailW:PROC, SetupDiDestroyDeviceInfoList:PROC
EXTERN CreateFileW:PROC, CloseHandle:PROC, GetLastError:PROC, GetTickCount64:PROC
EXTERN WinUsb_Initialize:PROC, WinUsb_Free:PROC, WinUsb_QueryInterfaceSettings:PROC
EXTERN WinUsb_QueryPipe:PROC, WinUsb_SetPipePolicy:PROC, WinUsb_ControlTransfer:PROC
EXTERN WinUsb_WritePipe:PROC, WinUsb_ReadPipe:PROC
EXTERN lstrcpyW:PROC, _wcsicmp:PROC, _stricmp:PROC, malloc:PROC, free:PROC
EXTERN memcpy:PROC, sprintf:PROC
EXTERN Say:PROC, ErrorLine:PROC, ParseUInt:PROC, ParseBccl:PROC, LookupField:PROC

PUBLIC ProbeDevice, CapturePcScan, scanData, scanSize

ReadBufferSize EQU 4096
TimeoutPolicy EQU 3
DefaultPipeTimeout EQU 10000
ReadSlice EQU 5000

.const
ALIGN 4
brotherInterface DD 10CCDC29h
                 DW 3219h, 4D95h
                 DB 82h, 0Ah, 5Ch, 22h, 0B4h, 6Bh, 22h, 0E2h
fieldFunction DB 'FUNCTION', 0
fieldSize DB 'SIZE', 0
fieldReason DB 'REASON', 0
wordPcScan DB 'PCSCAN', 0
wordComplete DB 'COMPLETE', 0
wordAck DB 'ACK', 0
wordSuccess DB 'SUCCESS', 0
ackCommand DB '@BCCL ACK', 0
commandEnd DB 13
probeFormat DB 'ScanNCut USB disponible. A0=0x%02X, OUT=0x%02X, IN=0x%02X.', 0
replyFormat DB '%llu ms  %s', 0
nativeErrorFormat DB '%s (Win32 %u).', 0
rejectedFormat DB 'La ScanNCut rechazó recibir el escaneo: %s.', 0
failedFormat DB 'La ScanNCut no completó el escaneo: %s.', 0
noReason DB 'sin motivo', 0
errEnumerate DB 'Windows no pudo enumerar las interfaces ScanNCut', 0
errDetail DB 'Windows no pudo leer la ruta de la ScanNCut', 0
errMissing DB 'No se encontró una ScanNCut conectada por USB. Verifica el cable y el controlador de Brother.', 0
errMultiple DB 'Hay varias máquinas ScanNCut conectadas. Deja conectada solo la que vas a usar.', 0
errBusy DB 'La ScanNCut está siendo utilizada por CanvasWorkspace u otra aplicación. Cierra la transferencia y vuelve a intentarlo.', 0
errOpen DB 'Windows no pudo abrir la ScanNCut por USB', 0
errInit DB 'No se pudo inicializar WinUSB para la ScanNCut', 0
errPipes DB 'La ScanNCut no expuso los endpoints Bulk IN/OUT esperados.', 0
errPipeQuery DB 'No se pudieron consultar los endpoints de la ScanNCut', 0
errPolicy DB 'No se pudo configurar el tiempo de espera USB de la ScanNCut', 0
errStatus DB 'No se pudo consultar el estado de la ScanNCut', 0
errShortStatus DB 'La ScanNCut devolvió un estado USB incompleto.', 0
errNotReady DB 'La ScanNCut no está lista para escanear.', 0
errSend DB 'No se pudieron enviar datos a la ScanNCut', 0
errShortWrite DB 'La transferencia USB se detuvo sin enviar el comando completo.', 0
errRead DB 'Se interrumpió la lectura USB del escaneo', 0
errTimeout DB 'La ScanNCut no terminó el escaneo a tiempo.', 0
errHeader DB 'El encabezado BCCL de la respuesta es inválido o excede el límite permitido.', 0
errSize DB 'La respuesta PCSCAN no anunció un tamaño válido de hasta 192 MiB.', 0
errAllocate DB 'No se pudo reservar memoria para el escaneo.', 0
errSuffix DB 'La respuesta PCSCAN no terminó después de los bytes anunciados.', 0
errFunction DB 'La ScanNCut respondió con una función distinta de PCSCAN.', 0
errEmpty DB 'La ScanNCut completó PCSCAN sin devolver una imagen.', 0

.data
deviceHandle DQ -1

.data?
usbHandle DQ ?
startTick DQ ?
deadlineTick DQ ?
scanData DQ ?
scanSize DD ?
bufferOffset DD ?
bufferCount DD ?
inputTimeout DD ?
replyLength DD ?
inputPipe DB ?
outputPipe DB ?
detailBuffer DB (WideCapacity * 2 + 8) DUP (?)
devicePath DW WideCapacity DUP (?)
readBuffer DB ReadBufferSize DUP (?)
replyBuffer DB (MaxHeader + 7) DUP (?)  ; reserva seis bytes para el delimitador DATA después del encabezado
parseBuffer DB (MaxHeader + 1) DUP (?)
ALIGN 8
replyFields DQ (MaxHeader / 2 + 2) DUP (?)
replyCommand DQ ?
logBuffer DB (MaxHeader + 128) DUP (?)

.code
; RCX apunta al prefijo del diagnóstico. Conserva el último error de la API al dar formato al mensaje.
EnterFrame UsbError, 38h
    mov [rsp+20h], rcx
    call GetLastError
    mov r9d, eax
    mov r8, [rsp+20h]
    lea rcx, logBuffer
    lea rdx, nativeErrorFormat
    call sprintf
    lea rcx, logBuffer
    call ErrorLine
LeaveFrame UsbError, 38h

EnterFrame UsbClose, 28h
    mov rcx, usbHandle
    test rcx, rcx
    jz closeFile
    call WinUsb_Free
    mov QWORD PTR usbHandle, 0
closeFile:
    mov rcx, deviceHandle
    cmp rcx, -1
    je done
    call CloseHandle
    mov QWORD PTR deviceHandle, -1
done:
LeaveFrame UsbClose, 28h

EnterFrame FindDevice, 88h
    lea rcx, brotherInterface
    xor edx, edx
    xor r8d, r8d
    mov r9d, 12h                  ; DIGCF_PRESENT | DIGCF_DEVICEINTERFACE
    call SetupDiGetClassDevsW
    cmp rax, -1
    je createFailed
    mov [rsp+38h], rax            ; conjunto de información de dispositivos
    mov DWORD PTR [rsp+40h], 0    ; índice dentro del conjunto
    mov WORD PTR devicePath, 0
enumerate:
    mov DWORD PTR [rsp+50h], 32   ; SP_DEVICE_INTERFACE_DATA.cbSize (x64)
    mov rcx, [rsp+38h]
    xor edx, edx
    lea r8, brotherInterface
    mov r9d, [rsp+40h]
    lea rax, [rsp+50h]
    mov [rsp+20h], rax
    call SetupDiEnumDeviceInterfaces
    test eax, eax
    jz enumerationEnded
    mov DWORD PTR detailBuffer, 8 ; SP_DEVICE_INTERFACE_DETAIL_DATA_W.cbSize (x64)
    mov rcx, [rsp+38h]
    lea rdx, [rsp+50h]
    lea r8, detailBuffer
    mov r9d, SIZEOF detailBuffer
    mov QWORD PTR [rsp+20h], 0
    mov QWORD PTR [rsp+28h], 0
    call SetupDiGetDeviceInterfaceDetailW
    test eax, eax
    jz detailFailed
    cmp WORD PTR devicePath, 0
    je rememberPath
    lea rcx, devicePath
    lea rdx, detailBuffer+4
    call _wcsicmp
    test eax, eax
    jz increment
    lea rcx, errMultiple
    call ErrorLine
    jmp cleanup
rememberPath:
    lea rcx, devicePath
    lea rdx, detailBuffer+4       ; DevicePath empieza en el desplazamiento 4
    call lstrcpyW
increment:
    inc DWORD PTR [rsp+40h]
    jmp enumerate
enumerationEnded:
    call GetLastError
    cmp eax, 259                 ; ERROR_NO_MORE_ITEMS
    jne enumerateFailed
    cmp WORD PTR devicePath, 0
    je deviceMissing
    mov eax, 1
    jmp cleanup
deviceMissing:
    lea rcx, errMissing
    call ErrorLine
    jmp cleanup
detailFailed:
    lea rcx, errDetail
    call UsbError
    jmp cleanup
enumerateFailed:
    lea rcx, errEnumerate
    call UsbError
cleanup:
    mov [rsp+44h], eax
    mov rcx, [rsp+38h]
    call SetupDiDestroyDeviceInfoList
    mov eax, [rsp+44h]
    jmp done
createFailed:
    lea rcx, errEnumerate
    call UsbError
done:
LeaveFrame FindDevice, 88h

; ECX contiene el punto de conexión y EDX el tiempo de espera en ms. EAX vale 1 si se aplicó o 0 si falló.
EnterFrame SetTimeout, 48h
    mov [rsp+30h], edx
    mov edx, ecx
    mov rcx, usbHandle
    mov r8d, TimeoutPolicy
    mov r9d, 4
    lea rax, [rsp+30h]
    mov [rsp+20h], rax
    call WinUsb_SetPipePolicy
    test eax, eax
    jnz done
    lea rcx, errPolicy
    call UsbError
done:
LeaveFrame SetTimeout, 48h

EnterFrame UsbOpen, 78h
    call FindDevice
    test eax, eax
    jz done
    lea rcx, devicePath
    mov edx, 0C0000000h           ; GENERIC_READ | GENERIC_WRITE
    xor r8d, r8d                  ; acceso exclusivo
    xor r9d, r9d
    mov QWORD PTR [rsp+20h], 3    ; OPEN_EXISTING
    mov QWORD PTR [rsp+28h], 40000080h ; FILE_FLAG_OVERLAPPED | FILE_ATTRIBUTE_NORMAL
    mov QWORD PTR [rsp+30h], 0
    call CreateFileW
    mov deviceHandle, rax
    cmp rax, -1
    je openFailed
    mov rcx, rax
    lea rdx, usbHandle
    call WinUsb_Initialize
    test eax, eax
    jz initFailed
    mov rcx, usbHandle
    xor edx, edx
    lea r8, [rsp+40h]             ; USB_INTERFACE_DESCRIPTOR
    call WinUsb_QueryInterfaceSettings
    test eax, eax
    jz pipeQueryFailed
    mov BYTE PTR inputPipe, 0
    mov BYTE PTR outputPipe, 0
    mov DWORD PTR [rsp+60h], 0    ; índice del punto de conexión
nextPipe:
    movzx eax, BYTE PTR [rsp+44h] ; bNumEndpoints
    cmp [rsp+60h], eax
    jae pipesFound
    mov rcx, usbHandle
    xor edx, edx
    mov r8d, [rsp+60h]
    lea r9, [rsp+50h]             ; WINUSB_PIPE_INFORMATION
    call WinUsb_QueryPipe
    test eax, eax
    jz pipeQueryFailed
    cmp DWORD PTR [rsp+50h], 2   ; UsbdPipeTypeBulk
    jne increment
    mov al, [rsp+54h]
    test al, 80h
    jz outputEndpoint
    mov inputPipe, al
    jmp increment
outputEndpoint:
    mov outputPipe, al
increment:
    inc DWORD PTR [rsp+60h]
    jmp nextPipe
pipesFound:
    cmp BYTE PTR inputPipe, 0
    je missingPipes
    movzx ecx, BYTE PTR outputPipe
    test ecx, ecx
    jz missingPipes
    mov edx, DefaultPipeTimeout
    call SetTimeout
    test eax, eax
    jz closeFailed
    movzx ecx, BYTE PTR inputPipe
    mov edx, DefaultPipeTimeout
    call SetTimeout
    test eax, eax
    jz closeFailed
    mov DWORD PTR inputTimeout, DefaultPipeTimeout
    jmp done
openFailed:
    call GetLastError
    cmp eax, 5
    je busy
    cmp eax, 32
    je busy
    lea rcx, errOpen
    call UsbError
    jmp done
busy:
    lea rcx, errBusy
    call ErrorLine
    jmp done
initFailed:
    lea rcx, errInit
    call UsbError
    jmp closeFailed
pipeQueryFailed:
    lea rcx, errPipeQuery
    call UsbError
    jmp closeFailed
missingPipes:
    lea rcx, errPipes
    call ErrorLine
closeFailed:
    call UsbClose
    xor eax, eax
done:
LeaveFrame UsbOpen, 78h

; EAX devuelve el byte de estado A0 o -1 si falló la consulta.
EnterFrame QueryStatus, 48h
    mov rcx, usbHandle
    mov rdx, 000100000000A0C1h    ; WINUSB_SETUP_PACKET empaquetado de 8 bytes, pasado por valor
    lea r8, [rsp+38h]
    mov r9d, 1
    lea rax, [rsp+3Ch]
    mov [rsp+20h], rax
    mov QWORD PTR [rsp+28h], 0
    call WinUsb_ControlTransfer
    test eax, eax
    jz transferFailed
    cmp DWORD PTR [rsp+3Ch], 1
    jne incomplete
    movzx eax, BYTE PTR [rsp+38h]
    jmp done
transferFailed:
    lea rcx, errStatus
    call UsbError
    jmp failed
incomplete:
    lea rcx, errShortStatus
    call ErrorLine
failed:
    mov eax, -1
done:
LeaveFrame QueryStatus, 48h

EnterFrame ProbeDevice, 48h
    mov DWORD PTR [rsp+30h], 0
    call UsbOpen
    test eax, eax
    jz done
    call QueryStatus
    cmp eax, -1
    je closeDevice
    lea rcx, logBuffer
    lea rdx, probeFormat
    mov r8d, eax
    movzx r9d, BYTE PTR outputPipe
    movzx eax, BYTE PTR inputPipe
    mov [rsp+20h], rax
    call sprintf
    lea rcx, logBuffer
    call Say
    mov DWORD PTR [rsp+30h], 1
closeDevice:
    call UsbClose
done:
    mov eax, [rsp+30h]
LeaveFrame ProbeDevice, 48h

; RCX apunta a los bytes y EDX contiene su longitud. Si una escritura es parcial, continúa con los bytes pendientes.
EnterFrame WriteSegment, 58h
    mov [rsp+38h], rcx
    mov [rsp+40h], edx
writeNext:
    mov rcx, usbHandle
    movzx edx, BYTE PTR outputPipe
    mov r8, [rsp+38h]
    mov r9d, [rsp+40h]
    lea rax, [rsp+44h]
    mov [rsp+20h], rax
    mov QWORD PTR [rsp+28h], 0
    call WinUsb_WritePipe
    test eax, eax
    jz transferFailed
    mov eax, [rsp+44h]
    test eax, eax
    jz incomplete
    cmp eax, [rsp+40h]
    ja incomplete
    add [rsp+38h], rax
    sub [rsp+40h], eax
    jnz writeNext
    mov eax, 1
    jmp done
transferFailed:
    lea rcx, errSend
    call UsbError
    jmp done
incomplete:
    lea rcx, errShortWrite
    call ErrorLine
done:
LeaveFrame WriteSegment, 58h

; RCX apunta al comando BCCL en su forma canónica. Envía por separado
; cada elemento, espacio, signo igual y retorno de carro final.
EnterFrame SendCommand, 48h
    mov [rsp+30h], rcx
nextSegment:
    mov rcx, [rsp+30h]
    mov al, [rcx]
    test al, al
    jz sendEnd
    mov edx, 1
    cmp al, ' '
    je send
    cmp al, '='
    je send
tokenLength:
    mov al, [rcx+rdx]
    test al, al
    jz send
    cmp al, ' '
    je send
    cmp al, '='
    je send
    inc edx
    jmp tokenLength
send:
    add [rsp+30h], rdx
    call WriteSegment
    test eax, eax
    jnz nextSegment
    jmp done
sendEnd:
    lea rcx, commandEnd
    mov edx, 1
    call WriteSegment
done:
LeaveFrame SendCommand, 48h

; Rellena el búfer por Bulk IN. Tras un paquete vacío, sigue leyendo la respuesta BCCL.
EnterFrame Refill, 58h
readAgain:
    call GetTickCount64
    mov rdx, deadlineTick
    sub rdx, rax
    jbe timeout
    cmp rdx, ReadSlice
    jbe setSlice
    mov edx, ReadSlice
setSlice:
    cmp edx, inputTimeout
    je readPipe
    mov inputTimeout, edx
    movzx ecx, BYTE PTR inputPipe
    call SetTimeout
    test eax, eax
    jz done
readPipe:
    mov rcx, usbHandle
    movzx edx, BYTE PTR inputPipe
    lea r8, readBuffer
    mov r9d, ReadBufferSize
    lea rax, [rsp+38h]
    mov [rsp+20h], rax
    mov QWORD PTR [rsp+28h], 0
    call WinUsb_ReadPipe
    test eax, eax
    jz readFailed
    mov eax, [rsp+38h]
    test eax, eax
    jz readAgain
    mov bufferCount, eax
    mov DWORD PTR bufferOffset, 0
    mov eax, 1
    jmp done
readFailed:
    call GetLastError
    cmp eax, 121                 ; ERROR_SEM_TIMEOUT
    je readAgain
    cmp eax, 1460                ; ERROR_TIMEOUT
    je readAgain
    lea rcx, errRead
    call UsbError
    jmp done
timeout:
    lea rcx, errTimeout
    call ErrorLine
done:
LeaveFrame Refill, 58h

EnterFrame ReadByte, 28h
    mov eax, bufferOffset
    cmp eax, bufferCount
    jb takeByte
    call Refill
    test eax, eax
    jz failed
    mov eax, bufferOffset
takeByte:
    lea rcx, readBuffer
    movzx eax, BYTE PTR [rcx+rax]
    inc DWORD PTR bufferOffset
    jmp done
failed:
    mov eax, -1
done:
LeaveFrame ReadByte, 28h

; EAX vale 1 si la respuesta termina en CR, 2 si hay datos binarios tras el encabezado
; o 0 si hubo un error. Guarda en replyBuffer el encabezado sin el marcador de datos.
EnterFrame ReadHeader, 38h
    mov DWORD PTR replyLength, 0
nextByte:
    call ReadByte
    cmp eax, -1
    je failed
    mov edx, replyLength
    lea rcx, replyBuffer
    cmp al, 13
    je terminated
    cmp edx, MaxHeader + 6
    jae invalid
    mov [rcx+rdx], al
    inc edx
    mov replyLength, edx
    cmp edx, 6
    jb nextByte
    cmp DWORD PTR [rcx+rdx-6], 54414420h ; ' DAT'
    jne nextByte
    cmp WORD PTR [rcx+rdx-2], 3D41h      ; 'A='
    jne nextByte
    sub edx, 6
    mov replyLength, edx
    mov BYTE PTR [rcx+rdx], 0
    mov eax, 2
    jmp done
terminated:
    cmp edx, MaxHeader
    ja invalid
    mov BYTE PTR [rcx+rdx], 0
    mov eax, 1
    jmp done
invalid:
    lea rcx, errHeader
    call ErrorLine
failed:
    xor eax, eax
done:
LeaveFrame ReadHeader, 38h

EnterFrame ParseReply, 38h
    lea rcx, parseBuffer
    lea rdx, replyBuffer
    mov r8d, replyLength
    call memcpy
    lea rcx, parseBuffer
    mov edx, replyLength
    lea r8, replyFields
    call ParseBccl
    mov replyCommand, rax
    test rax, rax
    jz invalid
    mov eax, 1
    jmp done
invalid:
    lea rcx, errHeader
    call ErrorLine
done:
LeaveFrame ParseReply, 38h

; La longitud anunciada determina el final de la imagen. CR y DATA= pueden
; aparecer dentro del JPEG o RGB y forman parte de los datos binarios.
EnterFrame ReadPayload, 48h
    lea rcx, replyFields
    lea rdx, fieldSize
    call LookupField
    mov rcx, rax
    mov edx, MaxScanBytes
    call ParseUInt
    cmp eax, 0
    jle invalidSize
    mov scanSize, eax
    mov ecx, eax
    call malloc
    mov scanData, rax
    test rax, rax
    jz allocFailed
    mov DWORD PTR [rsp+30h], 0    ; bytes copiados
nextChunk:
    mov eax, bufferCount
    sub eax, bufferOffset
    jnz copyChunk
    call Refill
    test eax, eax
    jz done
    jmp nextChunk
copyChunk:
    mov edx, scanSize
    sub edx, [rsp+30h]
    cmp eax, edx
    cmova eax, edx
    mov r8d, eax
    lea rdx, readBuffer
    mov ecx, bufferOffset
    add rdx, rcx
    mov ecx, [rsp+30h]
    add rcx, scanData
    add [rsp+30h], eax
    add bufferOffset, eax
    call memcpy
    mov eax, [rsp+30h]
    cmp eax, scanSize
    jb nextChunk
    mov eax, 1
    jmp done
invalidSize:
    lea rcx, errSize
    call ErrorLine
    jmp done
allocFailed:
    lea rcx, errAllocate
    call ErrorLine
done:
LeaveFrame ReadPayload, 48h

EnterFrame ReadSuffix, 38h
    call ReadByte
    cmp eax, -1
    je failed
    cmp al, 13
    je complete
    cmp al, ' '
    jne invalid
appendByte:
    mov edx, replyLength
    cmp edx, MaxHeader
    jae invalid
    lea rcx, replyBuffer
    mov [rcx+rdx], al
    inc DWORD PTR replyLength
    call ReadByte
    cmp eax, -1
    je failed
    cmp al, 13
    jne appendByte
complete:
    lea rcx, replyBuffer
    mov edx, replyLength
    mov BYTE PTR [rcx+rdx], 0
    call ParseReply
    jmp done
invalid:
    lea rcx, errSuffix
    call ErrorLine
failed:
    xor eax, eax
done:
LeaveFrame ReadSuffix, 38h

EnterFrame LogReply, 38h
    call GetTickCount64
    sub rax, startTick
    mov r8, rax
    lea rcx, parseBuffer
    mov r9, replyCommand
    sub r9, rcx
    lea rcx, replyBuffer
    add r9, rcx
    lea rcx, logBuffer
    lea rdx, replyFormat
    call sprintf
    lea rcx, logBuffer
    call Say
LeaveFrame LogReply, 38h

; RCX apunta al comando canónico y EDX contiene el tiempo de espera en milisegundos.
; Al completar la captura, el llamador libera scanData. Si falla, esta rutina libera la imagen parcial.
EnterFrame CapturePcScan, 58h
    mov [rsp+30h], rcx
    mov [rsp+38h], edx
    mov DWORD PTR [rsp+3Ch], 0     ; resultado
    mov QWORD PTR scanData, 0
    mov DWORD PTR scanSize, 0
    mov DWORD PTR bufferOffset, 0
    mov DWORD PTR bufferCount, 0
    call UsbOpen
    test eax, eax
    jz done
    call QueryStatus
    cmp eax, -1
    je closeDevice
    cmp eax, 1
    jne notReady
    mov rcx, [rsp+30h]
    call SendCommand
    test eax, eax
    jz closeDevice
    call GetTickCount64
    mov startTick, rax
    mov ecx, [rsp+38h]
    add rax, rcx
    mov deadlineTick, rax
nextReply:
    call ReadHeader
    test eax, eax
    jz closeDevice
    mov [rsp+40h], eax             ; 1 = texto, 2 = binario
    call ParseReply
    test eax, eax
    jz closeDevice
    cmp DWORD PTR [rsp+40h], 2
    jne classify
    call ReadPayload
    test eax, eax
    jz closeDevice
    call ReadSuffix
    test eax, eax
    jz closeDevice
classify:
    mov rcx, replyCommand
    lea rdx, wordComplete
    call _stricmp
    test eax, eax
    jz complete
    call LogReply
    cmp DWORD PTR scanSize, 0
    jne rejected
    mov rcx, replyCommand
    lea rdx, wordAck
    call _stricmp
    test eax, eax
    jz nextReply
rejected:
    lea rcx, replyFields
    lea rdx, fieldReason
    call LookupField
    test rax, rax
    cmovz rax, replyCommand
    mov r8, rax
    lea rdx, rejectedFormat
    jmp reportFailure
complete:
    lea rcx, replyFields
    lea rdx, fieldFunction
    call LookupField
    test rax, rax
    jz wrongFunction
    mov rcx, rax
    lea rdx, wordPcScan
    call _stricmp
    test eax, eax
    jnz wrongFunction
    ; Envía ACK a PCSCAN COMPLETE aunque REASON indique un fallo de escaneo.
    lea rcx, ackCommand
    call SendCommand
    test eax, eax
    jz closeDevice
    call LogReply
    lea rcx, replyFields
    lea rdx, fieldReason
    call LookupField
    lea rcx, noReason
    test rax, rax
    cmovz rax, rcx
    mov [rsp+48h], rax
    mov rcx, rax
    lea rdx, wordSuccess
    call _stricmp
    test eax, eax
    jnz scanFailed
    cmp DWORD PTR scanSize, 0
    je emptyScan
    lea rcx, replyFields
    lea rdx, fieldSize
    call LookupField
    mov rcx, rax
    mov edx, MaxScanBytes
    call ParseUInt
    cmp eax, scanSize
    jne sizeMismatch
    mov DWORD PTR [rsp+3Ch], 1
    jmp closeDevice
wrongFunction:
    call LogReply
    lea rcx, errFunction
    jmp basicFailure
emptyScan:
    lea rcx, errEmpty
    jmp basicFailure
sizeMismatch:
    lea rcx, errSize
    jmp basicFailure
notReady:
    lea rcx, errNotReady
basicFailure:
    call ErrorLine
    jmp closeDevice
scanFailed:
    mov r8, [rsp+48h]
    lea rdx, failedFormat
reportFailure:
    lea rcx, logBuffer
    call sprintf
    lea rcx, logBuffer
    call ErrorLine
closeDevice:
    call UsbClose
    cmp DWORD PTR [rsp+3Ch], 0
    jne done
    mov rcx, scanData
    call free
    mov QWORD PTR scanData, 0
    mov DWORD PTR scanSize, 0
done:
    mov eax, [rsp+3Ch]
LeaveFrame CapturePcScan, 58h

END
