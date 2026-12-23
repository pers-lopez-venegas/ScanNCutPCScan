; Derechos de autor © 2026 Personalizados López Venegas.
; SPDX-License-Identifier: GPL-2.0-only
OPTION CASEMAP:NONE

MaxHeader EQU 4096
MaxScanBytes EQU 192 * 1024 * 1024
WideCapacity EQU 32768
Utf8Capacity EQU WideCapacity * 4
StdOut EQU -11
StdErr EQU -12

; ABI de Windows x64. Reserva en la pila el espacio de respaldo y los argumentos de las llamadas.
EnterFrame MACRO procedure, bytes
procedure PROC FRAME
    sub rsp, bytes
    .allocstack bytes
    .endprolog
ENDM

LeaveFrame MACRO procedure, bytes
    add rsp, bytes
    ret
procedure ENDP
ENDM

Wide MACRO labelName, literal
    labelName LABEL WORD
    FORC character, literal
        DW '&character'
    ENDM
    DW 0
ENDM
