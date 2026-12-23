; Derechos de autor © 2026 Personalizados López Venegas.
; SPDX-License-Identifier: GPL-2.0-only
INCLUDE Common.inc

EXTERN GetStdHandle:PROC, GetConsoleMode:PROC, WriteConsoleW:PROC, WriteFile:PROC
EXTERN MultiByteToWideChar:PROC, WideCharToMultiByte:PROC, lstrlenW:PROC
EXTERN strtok_s:PROC, strcmp:PROC, _stricmp:PROC, strchr:PROC

PUBLIC PrintA, PrintW, PrintPath, Say, ErrorLine, ToUtf8
PUBLIC ParseUInt, ParseBccl, LookupField

.const
newline DB 13, 10, 0
bcclPrefix DB '@BCCL', 0
spaceDelimiter DB ' ', 0

.data?
wideOutput DW WideCapacity DUP (?)
utf8Output DB Utf8Capacity DUP (?)

.code
; RCX apunta al texto UTF-16 y EDX identifica el flujo estándar.
EnterFrame PrintW, 78h
    mov [rsp+40h], rcx             ; texto
    mov [rsp+48h], edx             ; identificador del flujo estándar
    call lstrlenW
    test eax, eax
    jz done
    mov [rsp+4Ch], eax             ; cantidad de caracteres sin el NUL
    mov ecx, [rsp+48h]
    call GetStdHandle
    mov [rsp+50h], rax             ; identificador del flujo
    mov rcx, rax
    lea rdx, [rsp+58h]
    call GetConsoleMode
    test eax, eax
    jz redirected
    mov rcx, [rsp+50h]
    mov rdx, [rsp+40h]
    mov r8d, [rsp+4Ch]
    lea r9, [rsp+58h]
    mov QWORD PTR [rsp+20h], 0
    call WriteConsoleW
    jmp done
redirected:
    mov ecx, 65001
    xor edx, edx
    mov r8, [rsp+40h]
    mov r9d, [rsp+4Ch]
    lea rax, utf8Output
    mov [rsp+20h], rax
    mov QWORD PTR [rsp+28h], Utf8Capacity
    mov QWORD PTR [rsp+30h], 0
    mov QWORD PTR [rsp+38h], 0
    call WideCharToMultiByte
    test eax, eax
    jz done
    mov r8d, eax
    mov rcx, [rsp+50h]
    lea rdx, utf8Output
    lea r9, [rsp+58h]
    mov QWORD PTR [rsp+20h], 0
    call WriteFile
done:
LeaveFrame PrintW, 78h

; RCX apunta al texto UTF-8 y EDX identifica el flujo estándar.
EnterFrame PrintA, 48h
    mov [rsp+30h], edx
    mov r8, rcx
    mov ecx, 65001
    xor edx, edx
    mov r9d, -1
    lea rax, wideOutput
    mov [rsp+20h], rax
    mov QWORD PTR [rsp+28h], WideCapacity
    call MultiByteToWideChar
    test eax, eax
    jz done
    lea rcx, wideOutput
    mov edx, [rsp+30h]
    call PrintW
done:
LeaveFrame PrintA, 48h

; RCX apunta al prefijo UTF-8, RDX a la ruta UTF-16 y R8D identifica el flujo estándar.
EnterFrame PrintPath, 38h
    mov [rsp+20h], rdx
    mov [rsp+28h], r8d
    mov edx, r8d
    call PrintA
    mov rcx, [rsp+20h]
    mov edx, [rsp+28h]
    call PrintW
    lea rcx, newline
    mov edx, [rsp+28h]
    call PrintA
    xor eax, eax
LeaveFrame PrintPath, 38h

Say PROC
    mov edx, StdOut
    jmp PrintLine
Say ENDP

ErrorLine PROC
    mov edx, StdErr
    jmp PrintLine
ErrorLine ENDP

EnterFrame PrintLine, 38h
    mov [rsp+20h], edx
    call PrintA
    lea rcx, newline
    mov edx, [rsp+20h]
    call PrintA
    xor eax, eax
LeaveFrame PrintLine, 38h

; RCX apunta a la entrada UTF-16, RDX al búfer del llamador y R8D indica su capacidad en bytes.
EnterFrame ToUtf8, 48h
    mov [rsp+20h], rdx
    mov [rsp+28h], r8
    mov QWORD PTR [rsp+30h], 0
    mov QWORD PTR [rsp+38h], 0
    mov r8, rcx
    mov ecx, 65001
    xor edx, edx
    mov r9d, -1
    call WideCharToMultiByte
LeaveFrame ToUtf8, 48h

; RCX apunta a los dígitos ASCII y EDX indica el máximo inclusivo. EAX devuelve el número o -1.
ParseUInt PROC
    test rcx, rcx
    jz invalid
    cmp BYTE PTR [rcx], 0
    je invalid
    xor eax, eax
    mov r8d, edx
nextDigit:
    movzx r9d, BYTE PTR [rcx]
    test r9d, r9d
    jz done
    sub r9d, '0'
    cmp r9d, 9
    ja invalid
    imul rax, rax, 10
    add rax, r9
    cmp rax, r8
    ja invalid
    inc rcx
    jmp nextDigit
invalid:
    mov eax, -1
done:
    ret
ParseUInt ENDP

; RCX apunta a la tabla de pares nombre-valor, que termina con un nombre nulo. RDX apunta al nombre buscado.
EnterFrame LookupField, 38h
    mov [rsp+20h], rcx
    mov [rsp+28h], rdx
nextField:
    mov rax, [rsp+20h]
    mov rcx, [rax]
    test rcx, rcx
    jz absent
    mov rdx, [rsp+28h]
    call _stricmp
    mov rdx, [rsp+20h]
    test eax, eax
    jz found
    add rdx, 16
    mov [rsp+20h], rdx
    jmp nextField
found:
    mov rax, [rdx+8]
    jmp done
absent:
    xor eax, eax
done:
LeaveFrame LookupField, 38h

; RCX apunta al encabezado ASCII modificable, EDX indica su longitud sin CR y R8 apunta a la tabla
; para los campos de un encabezado de MaxHeader bytes. RAX apunta al comando o es nulo si hubo un error.
EnterFrame ParseBccl, 68h
    test edx, edx
    jz invalid
    cmp edx, MaxHeader
    ja invalid
    xor eax, eax
validate:
    mov r9b, [rcx+rax]
    cmp r9b, 20h
    jb invalid
    cmp r9b, 7Eh
    ja invalid
    inc eax
    cmp eax, edx
    jb validate
    mov BYTE PTR [rcx+rax], 0
    mov [rsp+20h], r8              ; primer campo
    mov [rsp+28h], r8              ; posición del siguiente campo
    mov QWORD PTR [r8], 0
    lea rdx, spaceDelimiter
    lea r8, [rsp+30h]              ; contexto de strtok_s
    mov QWORD PTR [r8], 0
    call strtok_s
    test rax, rax
    jz invalid
    mov rcx, rax
    lea rdx, bcclPrefix
    call strcmp
    test eax, eax
    jnz invalid
    xor ecx, ecx
    lea rdx, spaceDelimiter
    lea r8, [rsp+30h]
    call strtok_s
    test rax, rax
    jz invalid
    mov [rsp+38h], rax             ; comando
nextToken:
    xor ecx, ecx
    lea rdx, spaceDelimiter
    lea r8, [rsp+30h]
    call strtok_s
    test rax, rax
    jz complete
    mov [rsp+40h], rax             ; nombre del campo
    mov rcx, rax
    mov edx, '='
    call strchr
    test rax, rax
    jz invalid
    cmp rax, [rsp+40h]
    je invalid
    cmp BYTE PTR [rax+1], 0
    je invalid
    mov BYTE PTR [rax], 0
    inc rax
    mov [rsp+48h], rax             ; valor del campo
    mov rcx, [rsp+20h]
    mov rdx, [rsp+40h]
    call LookupField
    test rax, rax
    jnz invalid
    mov rdx, [rsp+28h]
    mov rax, [rsp+40h]
    mov [rdx], rax
    mov rax, [rsp+48h]
    mov [rdx+8], rax
    add rdx, 16
    mov QWORD PTR [rdx], 0
    mov [rsp+28h], rdx
    jmp nextToken
complete:
    mov rax, [rsp+38h]
    jmp done
invalid:
    xor eax, eax
done:
LeaveFrame ParseBccl, 68h

END
