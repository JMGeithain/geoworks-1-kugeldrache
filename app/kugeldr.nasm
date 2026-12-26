; SPDX-License-Identifier: Apache-2.0
; Copyright 2026 Johannes Möller, Syhra
; Kugeldrache fuer das Ensemble-1.2-Profil / GeoWorks 1.28.
; Sprache: lang.inc ist leer (deutsch) oder enthaelt "%define LANG_EN 1".
;
; Spiel: Der kleine Drache Funki spuckt Feuerkugeln auf verzauberte
; Mauersteine. Jeder Treffer nimmt einem Stein einen Punkt; bei 0 zerfaellt er.
; Nach jedem Schuss rueckt die Mauer eine Reihe tiefer.
;
; Aufbau:
;  * Das Level liegt in den Feldern ctype/chp/... (12 Spalten je Zeile). shift
;    sagt, um wie viele Zeilen die Mauer schon gesunken ist.
;  * Kugeln stehen in balls (16 Bytes je Kugel), Koordinaten in 1/32 Pixel ab
;    der linken oberen Ecke des Spielfelds. ball_sub rechnet einen Teilschritt
;    von 4 Pixeln; tools/model.c rechnet genau dasselbe (Test, Level-Bot).
;  * Alles andere Bewegliche (Drache, Katze, Fackeln, Effekte) steht in slots
;    (32 Bytes je Figur, Reihenfolge = von hinten nach vorn).
;  * step rechnet 1/36 s weiter; render setzt nur die geaenderten Rechtecke im
;    Speicher neu zusammen (Hintergrund, Steine, Figuren, Kugeln) und zeichnet
;    jedes mit einem GrDrawBitmap. Deshalb flackert nichts.
;  * Der Hintergrund liegt gepackt in einer eigenen Ressource (bg.bin).
;
; Zeit: Der BIOS-Zaehler (18,2 Hz) gibt den Takt, je Zaehlung zwei Schritte. Das
; Spiel laeuft also auf jedem Rechner gleich schnell; langsame lassen Bilder aus.
;
; Geruest (Info-Dialog, Hilfe, Menues, Tick, Zeichnen) aus Wichtelwurf 1.0.
; Lesefuehrung durch diese Datei:
;   1. Konstanten: Spielfeld, Spielzustaende, Feldarten und die
;      Satzformate von Kugel (16 Bytes) und Figur (slot, 32 Bytes).
;   2. Methoden-Tabellen und Geruest: Oeffnen/Schliessen, Info-Dialog,
;      Menues, Vis-Objekt (Tasten und Maus aendern nur den Zustand).
;   3. Tick und Spielablauf: step rechnet 1/36 Sekunde weiter und
;      ruft je nach mode die passende step_*-Routine auf.
;   4. Kugelphysik: ball_sub bewegt eine Kugel um einen Teilschritt,
;      hit/tri_test/slant entscheiden Treffer und Abprall, damage/kill
;      lassen Steine zerfallen (Bombe als Schlange, nicht rekursiv).
;   5. Figuren-Behandler h_*: jede Figur bewegt sich in ihrem slot.
;   6. Ton ueber den PC-Lautsprecher, dann Zeichnen: render vergleicht
;      alt/neu, compose setzt ein Teilbild im Speicher zusammen,
;      pack macht daraus eine 4-Bit-Bitmap, blit zeichnet sie einmal.
;   7. Leiste, Tafel (Levelkarte/Sieg/Niederlage), Spielstand-Datei,
;      Daten und Variablen. Bilddaten stehen in art.inc, Level in
;      levels.inc (beide erzeugt, hier nicht kommentiert), die Nummern
;      der Bilder in artdef.inc und die Levelzahl in levdef.inc.
; Einheiten, wo nicht anders gesagt: Kugelorte in 1/32 Pixel ab der
; Spielfeldecke, Figurenorte in 1/16 Pixel, Zeiten in Schritten zu
; 1/36 Sekunde. Ganzzahlig gerechnet wird ueberall; es gibt kein
; Gleitkomma und keine Wurzel im Spielablauf.
%include "ensemble12.inc"
%include "lang.inc"
%include "artdef.inc"
%include "levdef.inc"
%define PROCESS_CLASS 0x40
; Feste Landschaftsgroesse SW x SH plus Leiste HUDH darunter: Alle
; Tabellen, Verstecke und Bildpositionen haengen an diesen Massen,
; layout skaliert die ganze Landschaft nur einfach oder doppelt.
; PX0..PY1 ist die Holztafel in der Mitte; gerade Zahlen, damit sie
; bei doppelter Groesse ohne Rest auf dem Pixelraster liegt.
; MAXR begrenzt ein Teilbild; der Speicherblock dafuer haelt erst
; ein Byte je Pixel (O_COMP, leicht zu uebermalen) und dahinter die
; gepackte 4-Bit-Bitmap (O_BMP, zwei Pixel je Byte, bei doppelter
; Groesse vierfache Flaeche). TRANSP ist die Farbnummer, die in
; Bildlaeufen durchsichtig bedeutet und nicht gemalt wird.
%define FONT_UI  0x0202             ; Berkeley
%define SW   624                    ; Burghof
%define SH   364
%define HUDH 36                     ; Leiste darunter
%define PX0  152                    ; Tafel (gerade Zahlen)
%define PY0  96
%define PX1  472
%define PY1  312
%define MAXR 96                     ; groesstes Teilbild
%define O_COMP 0                    ; ein Byte je Pixel
%define O_BMP  MAXR*MAXR            ; Bitmap-Kopf und 4-Bit-Zeilen, bis 2fach
%define BLKSIZE O_BMP+6+MAXR*MAXR*2
%define TRANSP 13

; Spielfeld: 12 Spalten zu 32 x 24 Pixel
; Spielfeld: 12 Spalten zu 32 Punkten, Zeilen zu 24 Punkten, ab
; FX0/FY0 in der Landschaft. MAXROWS begrenzt die Mauerhoehe, NC
; ist die Zahl aller Felder und damit die Groesse der Feldtabellen.
; CWU/CHU sind Feldmass in Kugeleinheiten (1/32 Pixel), FWU die
; ganze Spielfeldbreite darin. RAD ist der Kugelradius in denselben
; Einheiten (4 Punkte), LY die Lande- und Starthoehe der Kugeln.
; DRAGY ist Funkis Standlinie in Landschaftspunkten. NA ist die
; Zahl der Zielwinkel; 313 Werte zu je einem halben Grad decken
; den Halbkreis von flach links bis flach rechts ab. Die zugehoerige
; Geschwindigkeitstabelle atab steht in einer erzeugten Include-Datei.
; Warum LY und DRAGY genau diese Werte haben, folgt aus der
; Landschaftsgestaltung und ist im Code nicht weiter belegt.
%define FX0  120
%define FY0  12
%define COLS 12
%define MAXROWS 12
%define NC   COLS*MAXROWS
%define CWU  1024                   ; Feldbreite in 1/32 Pixel
%define CHU  768                    ; Feldhoehe
%define FWU  COLS*CWU
%define RAD  128                    ; halbe Kugel (4 Pixel)
%define LY   9600                   ; hier landen und starten die Kugeln
%define DRAGY 306
%define NA   313                    ; Zielwinkel, je 1/2 Grad

; Spielzustaende (mode): Genau einer gilt immer, und step, Eingaben
; und Tafel haengen daran. M_TITLE ist die Levelkarte, M_AIM Zielen,
; M_FLY Kugeln fliegen, M_MOVE Mauer sinkt und Funki laeuft,
; M_WIN/M_LOST zeigen die Tafel, M_PAUSE friert step ein und merkt
; sich den vorigen Zustand in oldmode.
; Spielzustand
%define M_TITLE 0                   ; Levelkarte
%define M_AIM   1
%define M_FLY   2
%define M_MOVE  3                   ; Drache laeuft, Mauer sinkt
%define M_WIN   4
%define M_LOST  5
%define M_PAUSE 6

; Feldarten in ctype: 0 leer, 1 ganzer Stein, 2 bis 5 Dreiecke,
; 6 Bombe, 7 Flaemmchen (gibt eine Zusatzkugel), 8 Blitz waagerecht,
; 9 Blitz senkrecht. Nur Arten bis K_BOMB zaehlen als zu zerlegende
; Steine (left); Flaemmchen und Blitze sind Hilfen, keine Ziele.
; cfx ist der Effektzaehler eines Feldes: unteres Halbbyte Restzeit
; des Blinkens, 10h/20h zeigen einen laufenden Blitz an.
; Feldarten: 1 Stein, 2-5 Dreieck (massiv unten links, unten rechts, oben links,
; oben rechts), 6 Bombe, 7 Flaemmchen, 8 Blitz waagerecht, 9 Blitz senkrecht
%define K_BOMB 6
%define K_FLAM 7
%define K_ZH   8
; cfx: unteres Nibble Restzeit, 0x00 Blinken, 0x10 Blitz -, 0x20 Blitz |

; Kugelsatz (16 Bytes): Ort und Geschwindigkeit in 1/32 Pixel je
; Teilschritt, Zustand B_ST, Bild B_SPR und das letzte Blitzfeld
; B_LAST, damit ein Blitz nur einmal je Durchflug zaehlt. B_OX/B_OY
; merken, wo die Kugel zuletzt gezeichnet wurde (NOX = nirgends);
; render_all vergleicht damit, statt alles neu zu zeichnen.
; MAXB begrenzt die Kugeln eines Schusses, NDOTS die Zielpunkte.
; Kugel
%define B_X    0
%define B_Y    2
%define B_VX   4
%define B_VY   6
%define B_ST   8                    ; 0 frei 1 fliegt 2 gelandet 3 faellt 4 Zielpunkt
%define B_SPR  9
%define B_LAST 10                   ; letztes Blitzfeld, damit es nur einmal zaehlt
%define B_OX   12                   ; so steht sie auf dem Bildschirm (Pixel)
%define B_OY   14
%define BSIZE  16
%define MAXB   60
%define NDOTS  22
%define NOX    0x8000

; Figurensatz (slot, 32 Bytes): Art, Zustand, Ort und Geschwindigkeit
; in 1/16 Pixel, Zaehler A_T, Bild, Spiegelung, Farbtabelle und
; A_CLIP als Hoehe, unter der die Figur unsichtbar ist (Fensterbank
; von Katze und Gespenst). A_P/A_Q sind freie Werte der jeweiligen
; Art (Phase, Wartezeit, Hoehe). Die A_O*-Felder merken das zuletzt
; gezeichnete Aussehen; A_OW null heisst: war nicht zu sehen.
; Darunter die Figurenarten T_*; handlers am Dateiende ordnet jeder
; Art ihren Behandler h_* zu, die Reihenfolge muss uebereinstimmen.
; Figur (slot)
%define A_TYPE 0
%define A_ST   1
%define A_X    2                    ; 1/16 Pixel
%define A_Y    4
%define A_VX   6
%define A_VY   8
%define A_T    10                   ; Zaehler
%define A_SPR  12                   ; Bild, 0xff = unsichtbar
%define A_MIR  13                   ; gespiegelt
%define A_MAP  14                   ; Farbtabelle
%define A_CLIP 16                   ; darunter unsichtbar (Fensterbank)
%define A_P    18
%define A_Q    20
%define A_OSPR 22                   ; so steht sie auf dem Bildschirm
%define A_OMIR 23
%define A_OX   24
%define A_OY   26
%define A_OW   28                   ; 0 = nicht zu sehen
%define A_OH   30
%define ASIZE  32
%define NOSPR  0xff

%define T_TWK   1
%define T_CAT   2
%define T_GHOST 3
%define T_TORCH 4
%define T_BAT   5
%define T_DRAG  6
%define T_EFF   7
%define T_LABEL 8
%define T_STAT  9

; Feste Plaetze in der slot-Tabelle: Die Reihenfolge ist die
; Malreihenfolge von hinten nach vorn. Sterne, Katze, Gespenst und
; Fackeln stehen hinter den Steinen, ab S_FG (Funki) davor, dann
; Effekte, aufsteigende Bilder und das Logo. NS ist die Gesamtzahl;
; SLOT(n) rechnet die Adresse eines festen Platzes aus.
; Die Schiebe-Makros SHR4/SAR4/SHL4 ersetzen Schieben um vier Stellen
; auf dem 8086, der das nur einzeln oder ueber CL kann; sie rechnen
; zwischen Pixeln und Sechzehntel-Pixeln um.
%define S_CAT   4
%define S_GHOST 5
%define S_BAT   8
%define S_FG    9                   ; ab hier vor den Steinen
%define S_DRAG  9
%define S_EFF   10
%define S_LABEL 22
%define S_LOGO  26
%define NS      28
%define SLOT(n) (slots+(n)*ASIZE)

%macro SHR4 1
 shr %1,1
 shr %1,1
 shr %1,1
 shr %1,1
%endmacro
%macro SAR4 1
 sar %1,1
 sar %1,1
 sar %1,1
 sar %1,1
%endmacro
%macro SHL4 1
 shl %1,1
 shl %1,1
 shl %1,1
 shl %1,1
%endmacro

; Prozessdaten und Kennungen des Geruests: V_WIN sagt, ob das
; Fenster offen ist und gezeichnet werden darf; V_ODS/V_OSI merken
; das Vis-Objekt der laufenden Nachricht, damit vis_ret/vis_super
; es unveraendert zurueckgeben koennen. VIS_CLASS/VIS_RES/VIS_CHUNK
; beschreiben die eigene Vis-Klasse, die postbuild.pl eintraegt;
; D_DLG ist der Info-Dialog, BG_RES der Hintergrund als Ressource.
; Diese Werte muessen zum SDK und zu postbuild.pl passen und sind
; hier nicht frei waehlbar; ihre Herkunft steht in der SDK-Vorlage.
; VIS_ENTER uebernimmt das Objektsegment als DS, weil die eigenen
; Variablen im Codesegment liegen und ueber CS angesprochen werden.
; Prozessdaten, wie in der SDK-Vorlage / Sokoban
%define V_WIN     0xAE
%define V_ODS     0xC0
%define V_OSI     0xC2
%define VIS_CLASS 0x100
%define V_FW   0xC4
%define V_FH   0xC6
%define V_WTAB 0xC8
%define V_INFO 0xCA
%define UI_RES   3
%define D_DLG    0xac               ; Info-Dialog (postbuild.pl)
%define INFO_W   300
%define INFO_H   262
%define FONT_BERK 0x0202
%define C_DLG    7
%define VIS_RES   11
%define BG_RES    12                ; Hintergrund (postbuild.pl)
%define VIS_CHUNK 0x22
%define MSG_TICK  0x0c30

%macro VIS_ENTER 0
 mov [es:V_ODS],ds
 mov [es:V_OSI],si
 push es
 pop ds
%endmacro

G1_METHOD 0x0a01, app_open
G1_METHOD 0x0a03, app_close
G1_METHOD 0x0004, meta_attach
G1_METHOD 0x0057, view_closed
G1_METHOD 0x0049, info_exposed
G1_METHOD 0x007b, info_kbd
G1_METHOD 0x0c03, info_menu
G1_METHOD 0x0c04, info_ok
G1_METHOD MSG_TICK, tick
G1_METHOD 0x0005, meta_detach
; Methoden-Tabellen: Erst die Prozess-Methoden (Oeffnen, Schliessen,
; Tick, Info), dann die Vis-Klasse mit ihrer Kennung G1VISCLS und
; den Methodennummern, zu denen die Einsprungpunkte in gleicher
; Reihenfolge stehen: Zeichnen, Tasten, Maus, dann die Menuepunkte
; Ton/Ziellinie/Karte/Loeschen und Neu/Pause/Zurueckholen.
; Wer hier eine Methode ergaenzt, muss Nummer und Adresse an
; derselben Stelle beider Listen eintragen, sonst ruft GEOS die
; falsche Routine auf.
vis_class_table:
 db 'G1VISCLS'
 dw 13
 dw 0x2071,0x0049,0x007b,0x00c3,0x0057,0x007a
 dw 0x0c10,0x0c11,0x0c12,0x0c13
 dw 0x0c20,0x0c21,0x0c22
 dw vis_draw,vis_exposed,vis_kbd_char,vis_start_select,vis_closed,vis_ptr
 dw m_sound,m_dots,m_map,m_clear
 dw m_new,m_pause,m_recall

app_open:
 push es
 pop ds
 mov word [V_WIN],0
 mov di,PROCESS_CLASS
 KCALL 489
 retf

; The application ends: stop the tick loop before its window goes away. A tick
; that draws while GEOS closes the window ends in "bad handle passed to
; system" (seen in GeoWorks 1.28).
meta_detach:
 mov word [es:V_WIN],0
 mov di,PROCESS_CLASS
 KCALL 489
 retf

app_close:
 mov word [es:V_WIN],0
 xor cx,cx
 retf

meta_attach:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

view_closed:
 cmp word [V_INFO],0
 je .main
 mov word [V_INFO],0
 jmp .super
.main:
 mov word [V_WIN],0
.super:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

; ---------------------------------------------------------------- info dialog
; Unveraendert aus Wichtelwurf 1.0 (BeispielApp 2.4).
info_menu:
 mov word [V_INFO],1
 mov ax,0x4197                    ; MSG_GEN_INTERACTION_INITIATE
 mov si,D_DLG
 call info_ui_call
 retf

info_ok:
 retf

info_kbd:
 test dl,0x81
 jnz .pass
 cmp cl,0x1b                      ; ESC
 jne .pass
 cmp word [V_INFO],1
 jne .pass
 mov ax,0x419a                    ; MSG_GEN_INTERACTION_DISMISS
 mov si,D_DLG
 call info_ui_call
 retf
.pass:
 mov di,PROCESS_CLASS
 KCALL 489
 retf

info_ui_call:
 push bx
 push di
 push ax
 mov bx,UI_RES
 KCALL 150                        ; GeodeGetResourceHandle
 pop ax
 mov di,0x80c0
 KCALL 169                        ; ObjMessage (call)
 pop di
 pop bx
 ret

info_exposed:
 mov di,cx
 KCALL 211                        ; GrCreateState
 KCALL 446                        ; GrBeginUpdate
 call info_bounds
 call info_paint
 KCALL 447                        ; GrEndUpdate
 KCALL 212                        ; GrDestroyState
 retf

info_bounds:
 push di
 KCALL 440                        ; GrGetWinBounds
 pop di
 push ax
 push bx
 push cx
 push dx
 mov si,ax
 or si,bx
 jz .not
 mov dx,ax
 xor cx,cx
 xor ax,ax
 push di
 KCALL 310                        ; GrApplyTranslation
 pop di
.not:
 pop dx
 pop cx
 pop bx
 pop ax
 sub cx,ax
 sub dx,bx
 inc cx
 inc dx
 mov [V_FW],cx
 mov [V_FH],dx
 ret

info_paint:
 mov al,C_DLG
 push di
 xor ah,ah
 KCALL 355                        ; GrSetAreaColor
 pop di
 xor ax,ax
 xor bx,bx
 mov cx,[V_FW]
 mov dx,[V_FH]
 push di
 KCALL 336                        ; GrFillRect
 pop di
 mov al,0
 push di
 xor ah,ah
 KCALL 359                        ; GrSetTextColor
 pop di
 mov si,info_tab
.l:
 mov al,[cs:si]
 or al,al
 jz .d
 mov bx,[cs:si+1]
 add si,3
 cmp al,1
 je .logo
 xor ah,ah
 push si
 push bx
 call info_font
 pop bx
 pop si
 call info_center
.skip:
 mov al,[cs:si]
 inc si
 or al,al
 jnz .skip
 jmp .l
.logo:
 push si
 mov ax,[V_FW]
 sub ax,72
 sar ax,1
 push di
 push ds
 push cs
 pop ds
 mov si,logo_bmp
 xor dx,dx
 xor cx,cx
 KCALL 326                        ; GrDrawBitmap
 pop ds
 pop di
 pop si
 jmp .l
.d:
 ret

info_font:
 push di
 mov bx,bw10
 cmp ax,12
 jb .t
 mov bx,bw12
.t:
 mov [V_WTAB],bx
 mov dx,ax
 mov cx,FONT_BERK
 xor ah,ah
 KCALL 366                        ; GrSetFont
 pop di
 push di
 xor al,al
 mov ah,0xff
 KCALL 362                        ; GrSetTextStyle
 pop di
 ret

info_center:
 push bx
 xor dx,dx
 push si
.w:
 mov al,[cs:si]
 or al,al
 jz .e
 inc si
 sub al,0x20
 jb .w
 xor ah,ah
 mov bx,ax
 add bx,[V_WTAB]
 mov al,[cs:bx]
 add dx,ax
 jmp .w
.e:
 pop si
 pop bx
 mov ax,[V_FW]
 sub ax,dx
 sar ax,1
 jns .x
 xor ax,ax
.x:
 push di
 push si
 push ds
 push cs
 pop ds
 xor cx,cx
 KCALL 330                        ; GrDrawText
 pop ds
 pop si
 pop di
 ret

; Groesse, y, Text (GEOS-Zeichen: 0x8A ae, 0x9A oe, 0x9F ue, 0xA7 sz)
info_tab:
 db 12
 dw 6
 db 'Kugeldrache',0
 db 12
 dw 24
 db 'Version 1.0',0
 db 1
 dw 46
%ifdef LANG_EN
 db 10
 dw 126
 db 'The little dragon Funki spits',0
 db 10
 dw 140
 db 'fireballs at enchanted bricks.',0
 db 10
 dw 154
 db 'Own code, characters and graphics',0
 db 10
 dw 168
 db 'in 8086 assembler for GeoWorks 1.*',0
%else
 db 10
 dw 126
 db 'Der kleine Drache Funki spuckt',0
 db 10
 dw 140
 db 'Feuerkugeln auf verzauberte Steine.',0
 db 10
 dw 154
 db 'Eigener Code, eigene Figuren, Grafik',0
 db 10
 dw 168
 db 'in 8086-Assembler f',0x9F,'r GeoWorks 1.*',0
%endif
 db 12
 dw 190
 db '2026 ',0xA9,' by M',0x9A,'llerjaner',0
 db 12
 dw 208
 db 'Johannes M',0x9A,'ller, Syhra',0
 db 10
 dw 228
%ifdef LANG_EN
 db 'Apache License 2.0',0
%else
 db 'Apache-Lizenz 2.0',0
%endif
 db 10
 dw 242
 db 'Build: 20261223-KUDR1',0
 db 0

; Menuepunkte aendern nur den Zustand; gezeichnet wird beim
; naechsten Tick. Darum steht hier kein Zeichnen, sondern nur
; Schalter, Neustart oder Tafelwechsel, und am Ende vis_ret.
; m_new und m_map tun vor dem ersten Zeichnen (inited null) nichts,
; weil es dann noch kein Level und keine Karte gibt. m_dots speichert
; die Ziellinien-Einstellung gleich mit, damit sie den Neustart
; ueberlebt. m_clear verlangt zweimaliges Waehlen: Der erste Klick
; setzt nur die Rueckfrage mit Zeitfenster suret, der zweite loescht
; alle Sterne, speichert und zeigt die Karte mit Bestaetigung.
; ---------------------------------------------------------------- Menues
; Sie aendern nur den Zustand; gezeichnet wird beim naechsten Tick.
m_new:                               ; Level neu beginnen
 VIS_ENTER
 cmp byte [cs:inited],0
 je .r
 cmp byte [cs:mode],M_TITLE
 je .r
 call start_level
.r:
 jmp vis_ret
m_pause:
 VIS_ENTER
 call toggle_pause
 jmp vis_ret
m_recall:
 VIS_ENTER
 call recall
 jmp vis_ret
m_sound:
 VIS_ENTER
 call toggle_sound
 jmp vis_ret
m_dots:                              ; Ziellinie
 VIS_ENTER
 xor byte [cs:dotson],1
 mov byte [cs:aimdirty],1
 call save_game
 jmp vis_ret
m_map:
 VIS_ENTER
 cmp byte [cs:inited],0
 je .r
 call show_title
.r:
 jmp vis_ret
m_clear:                             ; Spielstand loeschen: zweimal waehlen
 VIS_ENTER
 cmp byte [cs:inited],0
 je .r
 mov si,t_sure
 cmp word [cs:suret],0
 jne .do
 mov word [cs:suret],360
 call message
 mov word [cs:msgt],360
 jmp .r
.do:
 mov word [cs:suret],0
 xor bx,bx
.l:
 mov byte [cs:stars+bx],0
 inc bx
 cmp bx,NLEV
 jb .l
 mov word [cs:level],0
 call save_game
 call show_title
 mov si,t_cleared
 call message
.r:
 jmp vis_ret

toggle_sound:
 xor byte [cs:soundon],1
 call sound_off
 mov si,t_son
 cmp byte [cs:soundon],0
 jne .m
 mov si,t_soff
.m:
 call message
 jmp save_game

; Pause nur aus Zielen, Fliegen und Sinken heraus; auf der Karte
; und auf den Endtafeln gibt es nichts anzuhalten. Der alte Zustand
; bleibt in oldmode stehen, die Pausetafel liegt ueber dem Spiel
; (panelon) und full erzwingt ein volles Neuzeichnen danach, weil
; die Tafel das Spielfeld verdeckt hat.
toggle_pause:
 mov al,[cs:mode]
 cmp al,M_PAUSE
 je .go
 cmp al,M_AIM
 jb .r
 cmp al,M_MOVE
 ja .r
 mov [cs:oldmode],al
 mov byte [cs:mode],M_PAUSE
 mov byte [cs:panelon],1
 mov byte [cs:full],1
 jmp sound_off
.go:
 mov al,[cs:oldmode]
 mov [cs:mode],al
 mov byte [cs:panelon],0
 mov byte [cs:full],1
.r:
 ret

; Vis-Objekt: vis_draw ist der erste sichtbare Moment. Beim ersten
; Mal wird das Spiel eingerichtet (init_game); fehlt der Speicher
; fuer die Teilbilder, zeigt .nomem nur eine graue Flaeche statt zu
; stuerzen. Danach Fenstergrenzen und layout bestimmen, alles
; zeichnen und den Tick genau einmal starten (running).
; vis_exposed/vis_closed melden Sichtbarkeit an V_WIN weiter und
; reichen die Nachricht an die Oberklasse; vis_ret gibt das Objekt
; unveraendert zurueck, vis_super ruft die Oberklasse damit auf.
; ---------------------------------------------------------------- Vis-Objekt
vis_draw:
 VIS_ENTER
 mov word [V_WIN],1
 mov di,bp
 cmp byte [cs:inited],0
 jne .paint
 push di
 call init_game
 pop di
 cmp byte [cs:inited],0
 je .nomem
.paint:
 call win_bounds
 call layout
 call paint_all
 cmp byte [cs:running],0
 jne .r
 mov byte [cs:running],1
 call post_tick
.r:
 jmp vis_ret
.nomem:                                 ; kein Speicher fuer die Bilder
 mov al,8
 call set_area
 xor ax,ax
 xor bx,bx
 mov cx,4000
 mov dx,3000
 call fill_rect
 jmp vis_ret

vis_exposed:
 VIS_ENTER
 mov word [V_WIN],1
 mov ax,0x0049
 jmp vis_super

; Fenster zu oder Symbol: der Tick muss anhalten (Zeichnen ohne Fenster ist
; ein schwerer Fehler) und der Lautsprecher schweigen.
vis_closed:
 VIS_ENTER
 mov word [V_WIN],0
 call sound_off
 mov ax,0x0057
 jmp vis_super

vis_ret:
 mov si,[V_OSI]
 mov ds,[V_ODS]
 retf

vis_super:
 push ds
 pop es
 mov si,[V_OSI]
 mov ds,[V_ODS]
 mov di,VIS_CLASS
 KCALL 489
 retf

; Tasten: DL Bit 0 = losgelassen, Bit 7 = Umschalttaste
; Tastatur: Losgelassenes und Umschalttaste werden verworfen, damit
; ein Tastendruck nur einmal zaehlt. Pfeile drehen den Zielwinkel um
; je ein Grad (zwei Schritte zu einem halben Grad) und schalten das
; Zielen auf Tastatur um (mson null), damit die Maus es nicht gleich
; wieder ueberschreibt. Leertaste/Eingabe schiesst beim Zielen und
; bedeutet sonst Weiter (go_on). Buchstaben: N neu, R zurueckholen,
; P Pause, T Ton, L Karte; englisch zusaetzlich S und M.
; Behandelte Tasten werden mit 8000h als erledigt gemeldet, alle
; anderen gehen an die Oberklasse weiter (.pass).
vis_kbd_char:
 VIS_ENTER
 cmp byte [cs:inited],0
 je .pass
 test dl,0x81
 jnz .pass
 cmp ch,0xff
 jne .ascii
 cmp cl,0x0d                     ; Eingabe (GeoWorks 1.28 meldet FF0Dh)
 je .go
 mov ax,2
 cmp cl,0x92                     ; Pfeil rechts, links: 1 Grad
 je .turn
 neg ax
 cmp cl,0x93
 je .turn
 jmp .pass
.ascii:
 mov al,cl
 cmp al,' '
 je .go
 cmp al,13
 je .go
 or al,0x20
 cmp al,'n'
 je .new
 cmp al,'r'
 je .recall
 cmp al,'p'
 je .pause
 cmp al,'t'
 je .sound
%ifdef LANG_EN
 cmp al,'s'
 je .sound
%endif
 cmp al,'l'
 je .map
%ifdef LANG_EN
 cmp al,'m'
 je .map
%endif
.pass:
 mov ax,0x007b
 jmp vis_super
.turn:
 cmp byte [cs:mode],M_AIM
 jne .pass
 add ax,[cs:aim]
 jns .t1
 xor ax,ax
.t1:
 cmp ax,NA
 jb .t2
 mov ax,NA-1
.t2:
 mov [cs:aim],ax
 mov byte [cs:aimdirty],1
 mov byte [cs:mson],0            ; ab jetzt zielt die Tastatur
 jmp .eaten
.go:
 cmp byte [cs:mode],M_AIM
 jne .on
 call shoot
 jmp .eaten
.on:
 call go_on
 jmp .eaten
.new:
 cmp byte [cs:mode],M_TITLE
 je .eaten
 call start_level
 jmp .eaten
.recall:
 call recall
 jmp .eaten
.pause:
 call toggle_pause
 jmp .eaten
.map:
 call show_title
 jmp .eaten
.sound:
 call toggle_sound
.eaten:
 mov ax,0x8000
 jmp vis_ret

; Klick, Leertaste oder Eingabe, wenn gerade nicht gezielt wird
; Weiter-Klick oder -Taste ausserhalb des Zielens: Pause aufheben,
; im Flug Zeitraffer einschalten (aber erst nach kurzer Zeit, damit
; der Schuss-Klick als Doppelklick ihn nicht gleich ausloest), auf
; der Karte das gewaehlte Level starten und auf den Endtafeln erst
; nach overts Wartezeit weitergehen, damit man das Ergebnis sieht
; und nicht aus Versehen wegklickt. Nach dem letzten Level geht es
; zurueck zur Karte statt zu einem Level, das es nicht gibt.
go_on:
 mov al,[cs:mode]
 cmp al,M_PAUSE
 jne .n1
 jmp toggle_pause
.n1:
 cmp al,M_FLY
 jne .n2
 cmp word [cs:ft],12             ; ein Doppelklick soll nicht schon beschleunigen
 jb .r
 mov byte [cs:fast],1            ; Zeitraffer
 ret
.n2:
 cmp al,M_TITLE
 je .start
 cmp byte [cs:panelon],0
 je .r
 cmp word [cs:overt],50          ; nicht aus Versehen weiterklicken
 jb .r
 cmp al,M_LOST
 je .start
 cmp al,M_WIN
 jne .r
 mov ax,[cs:level]
 inc ax
 cmp ax,NLEV
 jae .title                      ; alles geschafft
 mov [cs:level],ax
.start:
 jmp start_level
.title:
 jmp show_title
.r:
 ret

; CX, DX = Fenster -> AX, BX = Burghof; CF = 1: daneben
to_board:
 cmp byte [cs:laid],0
 je .no
 mov ax,cx
 sub ax,[cs:ox0]
 mov bx,dx
 sub bx,[cs:oy0]
 cmp word [cs:scale],1
 je .s1
 sar ax,1
 sar bx,1
.s1:
 or ax,ax
 js .no
 cmp ax,SW
 jge .no
 or bx,bx
 js .no
 cmp bx,SH
 jge .no
 clc
 ret
.no:
 stc
 ret

; Linke Maustaste
; Linke Maustaste: Auf der Karte ein Level waehlen (map_hit rechnet
; den Klick in ein Level um, unlocked prueft die Freischaltung,
; sonst Rueckmeldung und Ton), beim Zielen erst auf den Klickpunkt
; zielen und sofort schiessen, sonst Weiter wie bei der Taste.
vis_start_select:
 VIS_ENTER
 call to_board
 jc .done
 cmp byte [cs:mode],M_TITLE
 je .map
 cmp byte [cs:mode],M_AIM
 je .aim
 call go_on
 jmp .done
.aim:
 call aim_at
 call shoot
 jmp .done
.map:
 call map_hit                    ; -> AX = Level
 jc .done
 call unlocked
 jc .locked
 mov [cs:level],ax
 call start_level
 jmp .done
.locked:
 mov si,t_locked
 call message
 mov si,snd_nope
 call play_sound
.done:
 mov ax,0x8000
 jmp vis_ret

; Mausbewegung: Funki schaut zum Zeiger
vis_ptr:
 VIS_ENTER
 push cx
 push dx
 push bp
 call to_board
 jc .off
 mov [cs:msx],ax                 ; auch merken, waehrend die Kugeln fliegen
 mov [cs:msy],bx
 mov byte [cs:mson],1
 cmp byte [cs:mode],M_AIM
 jne .off
 call aim_at
.off:
 pop bp
 pop dx
 pop cx
 mov ax,0x007a
 jmp vis_super

; AX, BX = Ziel im Burghof -> aim (Winkel 0 = links flach .. NA-1 = rechts flach)
; Zielwinkel zum Zeigerpunkt finden, ohne Winkelrechnung: Die
; Tabelle atab enthaelt je Winkel die Geschwindigkeit; gesucht ist
; der Winkel, dessen Richtung am besten zum Zielvektor passt.
; Das Kreuzprodukt vx*dy - vy*dx sagt fuer den mittleren Winkel,
; ob das Ziel links oder rechts davon liegt; so halbiert die Suche
; den Bereich SI..DI, bis ein Winkel uebrig ist (binaere Suche).
; dy wird auf mindestens -4 begrenzt, damit man nicht nach unten
; zielen kann. Nur bei geaendertem Winkel wird die Ziellinie neu
; gerechnet (aimdirty), sonst bliebe sie bei jeder Mausbewegung
; unnoetig neu zu berechnen.
aim_at:
 sub ax,FX0
 mov cx,[cs:lx]
 SHR4 cx
 shr cx,1
 sub ax,cx                       ; AX = dx, BX = dy ab der Schnauze
 sub bx,FY0+LY/32
 cmp bx,-4
 jle .ok
 mov bx,-4
.ok:
 mov [cs:tgx],ax
 mov [cs:tgy],bx
 xor si,si                       ; SI, DI = Grenzen der Suche
 mov di,NA-1
.l:
 cmp si,di
 jae .e
 mov bx,si
 add bx,di
 shr bx,1
 push bx
 shl bx,1
 shl bx,1
 mov ax,[cs:atab+bx]             ; vx * dy - vy * dx > 0: weiter rechts
 imul word [cs:tgy]
 mov cx,ax
 mov bp,dx
 mov ax,[cs:atab+bx+2]
 imul word [cs:tgx]
 sub cx,ax
 sbb bp,dx
 pop bx
 or bp,bp
 js .left
 jnz .right
 jcxz .left
.right:
 mov si,bx
 inc si
 jmp .l
.left:
 mov di,bx
 jmp .l
.e:
 cmp si,[cs:aim]
 je .r
 mov [cs:aim],si
 mov byte [cs:aimdirty],1
.r:
 ret

; SI = Text (mit 0 am Ende): kurz rechts in der Leiste zeigen
message:
 mov [cs:msgptr],si
 mov word [cs:msgt],72
 or byte [cs:huddirty],8
 ret

; Tick: post_tick schickt die eigene Tick-Nachricht in die Warteschlange
; des Prozesses; tick selbst rechnet aus dem BIOS-Zaehler (18,2 Hz),
; wie viele Schritte zu 1/36 Sekunde seit dem letzten Mal faellig
; sind (credit). Rueckstand wird begrenzt aufgeholt (hoechstens acht
; Schritte Guthaben, mehrere Schritte je Bild), damit ein langsamer
; Rechner Bilder auslaesst statt in einer Aufholspirale zu haengen.
; Gezeichnet wird einmal nach den Schritten: voll bei full, sonst
; nur Geaendertes ueber render_all plus Leiste. TimerSleep wartet
; etwa bis zum naechsten Schritt; bei Guthaben kuerzer, damit der
; zweite Schritt in der Mitte der BIOS-Zaehlung liegt.
; Ist das Fenster weg, haelt der Tick an und der Ton schweigt.
; ---------------------------------------------------------------- Tick
post_tick:
 KCALL 149                       ; GeodeGetProcessHandle -> BX
 mov ax,MSG_TICK
 xor cx,cx
 xor si,si
 xor dx,dx
 xor bp,bp
 mov di,0x4000                   ; MF_FORCE_QUEUE
 KCALL 169                       ; ObjMessage
 ret

; credit = Schritte, die laut Uhr noch fehlen (zwei je BIOS-Zaehlung)
tick:
 push es
 pop ds
 cmp word [V_WIN],0
 jne .on
 mov byte [cs:running],0         ; Fenster weg: anhalten
 call sound_off
 retf
.on:
 push es
 mov ax,0x40
 mov es,ax
 mov ax,[es:0x6c]                ; BIOS-Zaehler
 pop es
 mov bx,ax
 xchg [cs:biost],bx
 sub ax,bx
 cmp ax,4
 jbe .few
 mov ax,4
.few:
 shl ax,1
 add ax,[cs:credit]
 cmp ax,8
 jbe .c
 mov ax,8
.c:
 mov [cs:credit],ax
 or ax,ax
 jnz .some
 cmp byte [cs:full],0
 je .sleep
 jmp .draw
.some:
 mov cx,1
 cmp ax,3
 jb .n
 mov cx,ax                       ; im Rueckstand: mehrere Schritte je Bild
 dec cx
.n:
 mov [cs:steps],cx
 sub [cs:credit],cx
.step:
 call sound_step
 call step
 dec word [cs:steps]
 jnz .step
.draw:
 call gs_begin
 jc .sleep
 cmp byte [cs:full],0
 je .part
 call paint_all
 jmp .end
.part:
 call render_all
 call paint_hud
.end:
 call gs_end
.sleep:
 mov ax,1
 cmp word [cs:credit],0
 je .z
 inc ax                          ; der zweite Schritt etwa in der Mitte
.z:
 KCALL 184                       ; TimerSleep
 call post_tick
 retf

; Spielablauf: init_game holt den Teilbild-Speicherblock und sperrt
; die Hintergrund-Ressource fuer die ganze Laufzeit, nimmt den
; BIOS-Zaehler als Zufallsstart, laedt den Spielstand und setzt die
; festen Figuren aus statics in ihre slots (Orte von Pixeln in
; Sechzehntel umgerechnet). Kugeln gelten als nirgends gezeichnet
; (B_OX = NOX). Gestartet wird auf der Karte beim ersten Level
; ohne Sterne, damit man dort weitermacht, wo man aufgehoert hat.
; Schlaegt der Speicher fehl, bleibt inited null und vis_draw
; zeigt die graue Flaeche; kein Teilzustand wird benutzt.
; ---------------------------------------------------------------- Spielablauf
init_game:
 mov ax,BLKSIZE
 mov cx,0xc000
 KCALL 0                         ; MemAlloc, gesperrt und mit Nullen
 jc .r
 mov [cs:gseg],ax
 mov bx,BG_RES
 KCALL 150                       ; GeodeGetResourceHandle
 KCALL 5                         ; MemLock: bleibt bis zum Ende gesperrt
 or ax,ax
 jz .r
 mov [cs:bgseg],ax
 push es
 mov ax,0x40
 mov es,ax
 mov ax,[es:0x6c]
 pop es
 mov [cs:seed],ax
 mov [cs:biost],ax
 call load_game
 ; feste Figuren
 mov si,statics
.l:
 mov al,[cs:si]
 cmp al,NOSPR
 je .balls
 call slot_ptr                   ; AL -> BX
 call clear_slot
 mov al,[cs:si+1]
 mov [cs:bx+A_TYPE],al
 mov byte [cs:bx+A_ST],0
 mov al,[cs:si+2]
 mov [cs:bx+A_SPR],al
 mov al,[cs:si+3]
 xor ah,ah
 mov [cs:bx+A_P],ax
 mov ax,[cs:si+4]
 SHL4 ax
 mov [cs:bx+A_X],ax
 mov ax,[cs:si+6]
 SHL4 ax
 mov [cs:bx+A_Y],ax
 add si,8
 jmp .l
.balls:
 mov word [cs:SLOT(S_CAT)+A_CLIP],98     ; Fensterbaenke
 mov word [cs:SLOT(S_GHOST)+A_CLIP],98
 mov bx,balls
.b:
 mov word [cs:bx+B_OX],NOX
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .b
 mov byte [cs:inited],1
 ; Karte: beim ersten Level ohne Sterne weitermachen
 xor bx,bx
.f:
 cmp byte [cs:stars+bx],0
 je .have
 inc bx
 cmp bx,NLEV-1
 jb .f
.have:
 mov [cs:level],bx
 call show_title
.r:
 ret

clear_balls:
 mov bx,balls
.b:
 mov byte [cs:bx+B_ST],0
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .b
 ret

show_title:
 cmp byte [cs:inited],0
 je .r
 mov byte [cs:mode],M_TITLE
 mov byte [cs:panelon],1
 mov byte [cs:SLOT(S_LOGO)+A_SPR],SP_LOGO0
 mov byte [cs:SLOT(S_LOGO+1)+A_SPR],SP_LOGO1
 mov word [cs:rows],0
 mov word [cs:ncell],0
 mov word [cs:yoff],0
 mov word [cs:lx],FWU/2
 call clear_balls
 mov byte [cs:full],1
.r:
 ret

; AX = Level -> CF = 0: spielbar. Offen ist ein Level, wenn es selbst oder
; eines der beiden davor geschafft ist.
; Freischaltung: Ein Level ist offen, wenn es selbst oder eines der
; beiden davor schon Sterne hat. So kommt man an einer schweren
; Stelle vorbei, ohne dass die ganze Karte offen liegt. CF meldet
; verschlossen fuer Karte und Klickauswahl gleichermassen.
unlocked:
 mov bx,ax
 or bx,bx
 jz .yes
 cmp byte [cs:stars+bx],0
 jne .yes
 cmp byte [cs:stars+bx-1],0
 jne .yes
 cmp bx,2
 jb .no
 cmp byte [cs:stars+bx-2],0
 jne .yes
.no:
 stc
 ret
.yes:
 clc
 ret

; Level [level] laden (Format: tools/make_levels.py)
; Level laden: Kopf aus levels.inc (Zeilen, Kugelzahl, Sternziele,
; Zahl der Legenden-Eintraege), dann Legende (Art, Farbe, Haerte je
; Bildnummer) und Bild. shift senkt kurze Mauern, damit hohe Bilder
; oben nicht aus dem Feld ragen. Jedes Feld bekommt Art, Farbe und
; Haerte in die Tabellen ctype/ccol/chp; cmax merkt die Anfangs-
; haerte fuer die Risse. left zaehlt nur die zu zerlegenden Steine
; (Art bis Bombe). Dahinter steht der Levelname fuer die Leiste.
; Danach Spielwerte zuruecksetzen, Effekte und Logo loeschen,
; Zielen in der Mitte und Startton. Der genaue Levelaufbau steht
; in tools/make_levels.py; hier wird er nur gelesen, nicht geprueft.
start_level:
 mov bx,[cs:level]
 shl bx,1
 mov si,[cs:levtab+bx]
 xor ax,ax
 mov al,[cs:si]
 mov [cs:rows],ax
 mov cx,ax
 mov ax,7                        ; hohe Bilder ragen oben hinaus
 sub ax,cx
 jle .sh
 xor ax,ax
.sh:
 mov [cs:shift],ax
 xor ax,ax
 mov al,[cs:si+1]
 mov [cs:nballs],ax
 mov al,[cs:si+2]
 mov [cs:par3],ax
 mov al,[cs:si+3]
 mov [cs:par2],ax
 mov al,[cs:si+4]                ; Legende: Art, Farbe, Haerte
 add si,5
 mov dx,si
 mov cx,ax
 shl ax,1
 add ax,cx
 add si,ax                       ; SI = Bild
 xor di,di
 mov word [cs:left],0
 mov ax,[cs:rows]
 mov cx,COLS
 push dx
 mul cx
 pop dx
 mov [cs:ncell],ax
.c:
 cmp di,[cs:ncell]
 jae .fill
 xor ax,ax
 mov al,[cs:si]
 inc si
 or al,al
 jz .put                         ; AL = Art 0
 mov bx,ax
 dec bx
 add ax,bx
 add ax,bx                       ; 3 * (n-1) + 1
 mov bx,ax
 dec bx
 add bx,dx
 mov al,[cs:bx+1]
 mov [cs:ccol+di],al
 mov al,[cs:bx+2]
 mov [cs:chp+di],al
 mov [cs:cmax+di],al
 mov al,[cs:bx]
 cmp al,K_BOMB
 ja .put
 inc word [cs:left]
.put:
 mov [cs:ctype+di],al
 mov byte [cs:cfx+di],0
 mov byte [cs:cdirty+di],0
 mov byte [cs:cused+di],0
 inc di
 jmp .c
.fill:
 mov [cs:lname],si               ; dahinter steht der Name
 xor ax,ax
 mov [cs:score],ax
 mov [cs:turn],ax
 mov [cs:yoff],ax
 mov [cs:msgt],ax
 mov [cs:wint],ax
 mov [cs:tofire],ax
 mov [cs:panelon],al
 mov [cs:danger],al
 mov [cs:fast],al
 mov word [cs:lx],FWU/2
 mov word [cs:aim],NA/2
 call clear_balls
 mov bx,SLOT(S_EFF)
.e:
 call clear_slot
 add bx,ASIZE
 cmp bx,SLOT(S_LOGO)
 jb .e
 mov byte [cs:SLOT(S_LOGO)+A_SPR],NOSPR
 mov byte [cs:SLOT(S_LOGO+1)+A_SPR],NOSPR
 mov byte [cs:mode],M_AIM
 mov byte [cs:aimdirty],1
 mov byte [cs:full],1
 mov si,snd_start
 jmp play_sound

; Schuss ausloesen: Geschwindigkeit des Zielwinkels aus atab holen,
; alle Kugeln als noch abzufeuern merken und in den Flugzustand
; wechseln. Abgefeuert wird dann getaktet in step_fly, nicht alle
; auf einmal. turn zaehlt den Schuss fuer Sterne und Leiste,
; newx bleibt ungesetzt, bis die erste Kugel landet.
shoot:
 cmp byte [cs:mode],M_AIM
 jne .r
 call clear_balls
 mov bx,[cs:aim]
 shl bx,1
 shl bx,1
 mov ax,[cs:atab+bx]
 mov [cs:vx0],ax
 mov ax,[cs:atab+bx+2]
 mov [cs:vy0],ax
 mov ax,[cs:nballs]
 mov [cs:tofire],ax
 xor ax,ax
 mov [cs:ft],ax
 mov [cs:firet],ax
 mov [cs:combo],ax
 mov [cs:extra],ax
 mov [cs:flying],ax
 mov [cs:fast],al
 mov word [cs:newx],-1
 inc word [cs:turn]
 mov byte [cs:mode],M_FLY
 or byte [cs:huddirty],2
.r:
 ret

; alle Kugeln fallen sofort herunter
; Zurueckholen: Noch nicht abgefeuerte Kugeln streichen und alle
; fliegenden in den Fallzustand setzen; sie fallen gerade herunter
; und landen, statt weiter abzufliegen. So endet ein Schuss schnell,
; wenn nichts mehr zu treffen ist.
recall:
 cmp byte [cs:mode],M_FLY
 jne .r
 mov word [cs:tofire],0
 mov bx,balls
.b:
 cmp byte [cs:bx+B_ST],1
 jne .n
 mov byte [cs:bx+B_ST],3
.n:
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .b
.r:
 ret

; 1/36 Sekunde
; Ein Schritt zu 1/36 Sekunde: erst alle Figuren ueber ihre
; Behandler bewegen (A_T zaehlt fuer jeden mit), dann die
; Zeitzaehler fuer Rueckfrage und Meldung, die Feld-Effekte und
; schliesslich die Zustandsroutine. In Pause geschieht nichts,
; auch die Figuren stehen still; nur der Tick zeichnet die Tafel.
step:
 cmp byte [cs:mode],M_PAUSE
 jne .go
 ret
.go:
 inc word [cs:clk]
 xor ax,ax
 mov bx,slots
.l:
 mov al,[cs:bx+A_TYPE]
 or al,al
 jz .n
 xor ah,ah
 shl ax,1
 mov si,ax
 push bx
 inc word [cs:bx+A_T]
 call [cs:handlers+si]
 pop bx
.n:
 add bx,ASIZE
 cmp bx,SLOT(NS)
 jb .l
 cmp word [cs:suret],0
 je .m
 dec word [cs:suret]
.m:
 cmp word [cs:msgt],0
 je .c
 dec word [cs:msgt]
 jnz .c
 or byte [cs:huddirty],8
.c:
 call step_cells
 cmp word [cs:overt],1000
 jae .o
 inc word [cs:overt]
.o:
 mov al,[cs:mode]
 cmp al,M_AIM
 je step_aim
 cmp al,M_FLY
 je step_fly
 cmp al,M_MOVE
 je step_move
 cmp al,M_WIN
 je step_win
 ret

; Zeitzaehler der Felder; Flaemmchen, Blitze und Zuendschnuere flackern
; Feld-Effekte weiterzaehlen: Blinkende Steine und laufende Blitze
; werden als geaendert markiert (cdirty), damit render_all nur
; diese Felder neu zeichnet. Flaemmchen, Blitze und Bomben-
; Zuendschnuere wechseln ihr Bild im Takt der Uhr; dafuer genuegt
; es, sie alle acht Schritte als geaendert zu markieren.
step_cells:
 xor di,di
 mov dl,[cs:clk]
 and dl,7
.l:
 cmp di,[cs:ncell]
 jae .r
 mov al,[cs:cfx+di]
 or al,al
 jz .n
 dec al
 test al,15
 jnz .s
 xor al,al
 jmp .d
.s:
 cmp al,0x10                     ; Blitze zucken in jedem Schritt
 jb .t
.d:
 mov byte [cs:cdirty+di],1
.t:
 mov [cs:cfx+di],al
.n:
 or dl,dl
 jnz .x
 cmp byte [cs:ctype+di],K_BOMB
 jb .x
 mov byte [cs:cdirty+di],1
.x:
 inc di
 jmp .l
.r:
 ret

; Zielen: Nur wenn sich der Winkel geaendert hat, die Ziellinie
; neu rechnen. Sonst steht alles still und es wird nichts gezeichnet.
step_aim:
 cmp byte [cs:aimdirty],0
 je .r
 mov byte [cs:aimdirty],0
 jmp make_dots
.r:
 ret

; Flug: Kugeln im Abstand von zwei Schritten abfeuern, bis alle
; draussen sind. Jede fliegende oder fallende Kugel macht drei
; Teilschritte je Schritt, im Zeitraffer oder nach langer Flugzeit
; sechs; so bleibt die Physik je Teilschritt gleich, nur die Zeit
; laeuft schneller. Nach 25 Sekunden werden die Kugeln zurueckgeholt,
; damit eine ewig abprallende Kugel den Schuss nicht blockiert.
; Landet eine Kugel, zaehlt sie nicht mehr als fliegend; die erste
; gelandete bleibt als Zielpunkt liegen (Zustand 5), dorthin laeuft
; Funki spaeter. Sind alle Steine weg, geht es sofort zum Sieg,
; auch mitten im Teilschritt; ist keine Kugel mehr unterwegs und
; keine mehr abzufeuern, endet der Zug mit end_turn.
step_fly:
 mov ax,[cs:tofire]
 or ax,ax
 jz .fired
 cmp word [cs:firet],0
 jne .wait
 mov bx,[cs:nballs]
 sub bx,ax
 SHL4 bx                         ; BSIZE = 16
 add bx,balls
 call new_ball
 dec word [cs:tofire]
 inc word [cs:flying]
 mov word [cs:firet],2
 or byte [cs:huddirty],4
 mov si,snd_spit
 call play_soft
.wait:
 dec word [cs:firet]
.fired:
 inc word [cs:ft]
 cmp word [cs:ft],900            ; 25 s: genug gewartet
 jne .nr
 call recall
.nr:
 mov cx,3
 cmp byte [cs:fast],0
 jne .six
 cmp word [cs:ft],216
 jb .nf
.six:
 mov cx,6
.nf:
 mov [cs:subs],cx
 mov bx,balls
.ball:
 mov al,[cs:bx+B_ST]
 cmp al,1
 je .fly
 cmp al,3
 jne .next
.fly:
 mov cx,[cs:subs]
.sub:
 push cx
 call ball_sub
 pop cx
 jc .landed
 cmp word [cs:left],0
 je won
 loop .sub
 jmp .next
.landed:
 mov byte [cs:bx+B_ST],2
 mov word [cs:bx+B_Y],LY
 dec word [cs:flying]
 cmp word [cs:newx],0
 jge .next
 mov ax,[cs:bx+B_X]
 mov [cs:newx],ax
 mov byte [cs:bx+B_ST],5         ; die erste bleibt liegen: dorthin laeuft Funki
.next:
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .ball
 cmp word [cs:left],0            ; (gleich im letzten Teilschritt)
 je won
 mov ax,[cs:tofire]
 or ax,[cs:flying]
 jnz .r
 jmp end_turn
.r:
 ret

new_ball:                            ; BX = Kugel
 mov ax,[cs:lx]
 mov [cs:bx+B_X],ax
 mov word [cs:bx+B_Y],LY
 mov ax,[cs:vx0]
 mov [cs:bx+B_VX],ax
 mov ax,[cs:vy0]
 mov [cs:bx+B_VY],ax
 mov byte [cs:bx+B_ST],1
 mov word [cs:bx+B_LAST],-1
 ret

won:
 mov byte [cs:mode],M_WIN
 mov word [cs:wint],0
 mov word [cs:tofire],0
 mov ax,[cs:turn]                ; Sterne nach Schuessen
 mov cl,3
 cmp ax,[cs:par3]
 jbe .s
 dec cx
 cmp ax,[cs:par2]
 jbe .s
 dec cx
.s:
 mov [cs:nstars],cl
 mov bx,[cs:level]
 cmp cl,[cs:stars+bx]
 jbe .sv
 mov [cs:stars+bx],cl
.sv:
 call save_game
 mov si,snd_win
 jmp play_sound

; Funki huepft, die uebrigen Kugeln fallen; dann die Tafel
step_win:
 mov bx,balls
.b:
 mov al,[cs:bx+B_ST]
 cmp al,1
 je .f
 cmp al,3
 jne .n
.f:
 add word [cs:bx+B_Y],384
 cmp word [cs:bx+B_Y],LY
 jb .n
 mov byte [cs:bx+B_ST],0
.n:
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .b
 cmp byte [cs:panelon],0
 jne .r
 inc word [cs:wint]
 cmp word [cs:wint],44
 jb .r
 mov byte [cs:panelon],1
 mov byte [cs:full],1
 mov word [cs:overt],0
.r:
 ret

; Alle Kugeln sind zurueck: Mauer eine Zeile tiefer
; Zugende: Funkis neue Stelle ist der Landeplatz der ersten Kugel,
; aber mindestens eine Spalte vom Rand weg, damit er nicht halb
; aus dem Feld steht. Zusatzkugeln aus Flaemmchen kommen zur
; Kugelzahl dazu, gedeckelt bei MAXB. Die Mauer sinkt eine Zeile
; (shift); benutzte Blitze erlischen dabei. Dann wird geprueft,
; ob ein Stein die Warn- oder die Bodenlinie erreicht hat: Warnung
; in der vorletzten Reihe, verloren unter der letzten. Hilfsfelder
; unter der Linie verschwinden einfach. yoff startet die Sink-
; bewegung bei -24 Punkten, fielddirty laesst das Feld neu zeichnen.
end_turn:
 mov ax,[cs:newx]
 or ax,ax
 jns .x
 mov ax,[cs:lx]
.x:
 cmp ax,CWU
 jge .x1
 mov ax,CWU
.x1:
 cmp ax,FWU-CWU
 jle .x2
 mov ax,FWU-CWU
.x2:
 mov [cs:newx],ax
 mov ax,[cs:nballs]
 add ax,[cs:extra]
 cmp ax,MAXB
 jbe .b
 mov ax,MAXB
.b:
 mov [cs:nballs],ax
 or byte [cs:huddirty],4
 inc word [cs:shift]
 mov byte [cs:lost],0
 mov byte [cs:danger],0
 xor di,di
 xor dx,dx                       ; DX = Zeile
 xor cx,cx                       ; CX = Spalte
.c:
 cmp di,[cs:ncell]
 jae .done
 mov al,[cs:ctype+di]
 or al,al
 jz .n
 cmp byte [cs:cused+di],0
 je .u
 mov byte [cs:cused+di],0        ; benutzter Blitz erlischt
 mov byte [cs:ctype+di],0
 jmp .n
.u:
 mov bx,dx
 add bx,[cs:shift]
 cmp bx,10
 jl .n
 jg .low
 cmp al,K_BOMB
 ja .n
 mov byte [cs:danger],1
 jmp .n
.low:
 cmp al,K_BOMB
 ja .gone
 mov byte [cs:lost],1
 jmp .n
.gone:
 mov byte [cs:ctype+di],0
.n:
 inc di
 inc cx
 cmp cx,COLS
 jb .c
 xor cx,cx
 inc dx
 jmp .c
.done:
 mov word [cs:yoff],-24
 mov byte [cs:fielddirty],1
 mov byte [cs:mode],M_MOVE
 mov si,snd_sink
 jmp play_sound

; Funki laeuft zur neuen Stelle, die Mauer sinkt
; Sinken und Laufen laufen gleichzeitig: Die Mauer gleitet in
; Vier-Punkt-Schritten an ihren Platz, Funki laeuft mit sechs
; Punkten je Schritt zur neuen Stelle und spiegelt sich je nach
; Richtung. Erst wenn beides fertig ist, geht es weiter: verloren
; zur Tafel, sonst zum Zielen, bei Maussteuerung gleich wieder auf
; den gemerkten Zeigerstand gerichtet. Gefahr meldet die Leiste.
step_move:
 cmp word [cs:yoff],0
 je .walk
 add word [cs:yoff],4
 mov byte [cs:fielddirty],1
.walk:
 mov ax,[cs:newx]
 sub ax,[cs:lx]
 jz .there
 mov cx,192                      ; 6 Pixel je Schritt
 or ax,ax
 jns .right
 neg cx
 cmp ax,cx
 jge .last
 jmp .go
.right:
 cmp ax,cx
 jle .last
.go:
 add [cs:lx],cx
 ret
.last:
 mov ax,[cs:newx]
 mov [cs:lx],ax
.there:
 cmp word [cs:yoff],0
 je .stop
 ret
.stop:
 call clear_balls
 cmp byte [cs:lost],0
 jne .lost
 mov byte [cs:mode],M_AIM
 mov byte [cs:aimdirty],1
 cmp byte [cs:mson],0            ; Maus: von der neuen Stelle wieder dorthin
 je .key
 mov ax,[cs:msx]
 mov bx,[cs:msy]
 call aim_at
.key:
 cmp byte [cs:danger],0
 je .r
 mov si,t_danger
 call message
 mov si,snd_nope
 jmp play_sound
.r:
 ret
.lost:
 mov byte [cs:mode],M_LOST
 mov byte [cs:panelon],1
 mov byte [cs:full],1
 mov word [cs:overt],0
 mov si,snd_lost
 jmp play_sound

; Kugelphysik: Ein Teilschritt bewegt die Kugel erst waagerecht,
; dann senkrecht, jeweils mit Trefferpruefung an der neuen Stelle.
; Getrennte Achsen machen den Abprall einfach: An einer Kante wird
; nur die Geschwindigkeit dieser Achse umgekehrt, an einer Schraege
; spiegelt slant den ganzen Vektor. Waende kehren ebenfalls nur
; die betroffene Achse um. Fallende Kugeln (Zustand 3) gehen gerade
; herunter. Gelandet ist eine Kugel, wenn sie abwaerts die Lande-
; hoehe erreicht; aufwaerts darf sie dort sein, ohne zu landen.
; Danach die Hilfsfelder unter der Kugelmitte: Flaemmchen gibt eine
; Zusatzkugel und verschwindet, Blitz loest seine Zeile oder Spalte
; aus und wird als benutzt markiert. Bei der Geisterkugel der
; Ziellinie (ghost) geschieht davon nichts und kein Stein nimmt
; Schaden; sie zeigt nur den Weg.
; ---------------------------------------------------------------- Kugelphysik
; BX = Kugel, ein Teilschritt. CF = 1: gelandet. Wie sub() in tools/model.c.
ball_sub:
 cmp byte [cs:bx+B_ST],3
 jne .fly
 add word [cs:bx+B_Y],256
 cmp word [cs:bx+B_Y],LY
 jae .land
 clc
 ret
.land:
 stc
 ret
.fly:
 mov ax,[cs:bx+B_X]              ; erst waagerecht ...
 add ax,[cs:bx+B_VX]
 cmp ax,RAD
 jl .wx
 cmp ax,FWU-RAD
 jg .wx
 mov [cs:hnx],ax
 mov dx,[cs:bx+B_Y]
 mov [cs:hny],dx
 call hit
 mov al,[cs:hres]
 or al,al
 jz .okx
 cmp al,2
 je .hx
 ja .y
.wx:
 neg word [cs:bx+B_VX]
 jmp .y
.hx:
 call slant
 jmp .y
.okx:
 mov ax,[cs:hnx]
 mov [cs:bx+B_X],ax
.y:
 mov ax,[cs:bx+B_Y]              ; ... dann senkrecht
 add ax,[cs:bx+B_VY]
 cmp ax,RAD
 jl .wy
 mov [cs:hny],ax
 mov dx,[cs:bx+B_X]
 mov [cs:hnx],dx
 call hit
 mov al,[cs:hres]
 or al,al
 jz .oky
 cmp al,2
 je .hy
 ja .moved
.wy:
 neg word [cs:bx+B_VY]
 jmp .moved
.hy:
 call slant
 jmp .moved
.oky:
 mov ax,[cs:hny]
 mov [cs:bx+B_Y],ax
.moved:
 cmp word [cs:bx+B_VY],0
 jle .up
 cmp word [cs:bx+B_Y],LY
 jge .land
.up:
 cmp byte [cs:ghost],0
 jne .r
 ; Flaemmchen oder Blitz unter der Kugelmitte?
 mov ax,[cs:bx+B_Y]
 xor dx,dx
 mov cx,CHU
 div cx
 sub ax,[cs:shift]
 js .none
 cmp ax,[cs:rows]
 jge .none
 mov [cs:hr],ax
 mov cx,COLS
 mul cl
 mov si,ax
 mov ax,[cs:bx+B_X]
 mov cl,10
 shr ax,cl
 mov [cs:hc],ax
 add si,ax
 mov al,[cs:ctype+si]
 cmp al,K_FLAM
 jb .none
 je .flam
 cmp [cs:bx+B_LAST],si
 je .r
 mov [cs:bx+B_LAST],si
 mov byte [cs:cused+si],1
 push bx
 cmp al,K_ZH
 je .row
 call bolt_col
 jmp .bolt
.row:
 call bolt_row
.bolt:
 mov si,snd_bolt
 call play_soft
 pop bx
 clc
 ret
.flam:
 mov byte [cs:ctype+si],0
 mov byte [cs:cdirty+si],1
 inc word [cs:extra]
 push bx
 mov dl,SP_PLUS1
 call label
 mov si,snd_flam
 call play_sound
 pop bx
 clc
 ret
.none:
 mov word [cs:bx+B_LAST],-1
.r:
 clc
 ret

; Prueft die Kugel bei hnx, hny. hres: 0 frei, 1 Kante, 2 Schraege (hsx, hsy),
; 3 Schraege, von der sie sich schon entfernt. Erhaelt BX.
; Trefferpruefung an der Zielstelle hnx/hny: Die Kugel ueberdeckt
; wegen ihres Radius bis zu vier Felder; alle werden angesehen.
; Ergebnis in hres: 0 frei, 1 Kante, 2 Schraege, 3 Schraege, von
; der sich die Kugel schon entfernt (dann kein Abprall, sonst
; wuerde sie an der Schraege kleben). Ganze Steine und Bomben sind
; immer Kante, Dreiecke entscheidet tri_test. Schaden nimmt jeder
; getroffene Stein sofort, auch wenn der Abprall von einem anderen
; Feld kommt; bei der Geisterkugel unterbleibt der Schaden.
; Eine Kante schlaegt eine Schraege, wenn beide getroffen werden,
; damit die Kugel nicht durch eine Ecke in den Stein laeuft.
hit:
 mov byte [cs:hres],0
 mov cl,10
 mov ax,[cs:hnx]
 sub ax,RAD
 shr ax,cl
 mov [cs:hc0],ax
 mov ax,[cs:hnx]
 add ax,RAD-1
 shr ax,cl
 mov [cs:hc1],ax
 mov cx,CHU
 mov ax,[cs:hny]
 sub ax,RAD
 xor dx,dx
 div cx
 sub ax,[cs:shift]
 mov [cs:hr],ax
 mov ax,[cs:hny]
 add ax,RAD-1
 xor dx,dx
 div cx
 sub ax,[cs:shift]
 mov [cs:hr1],ax
.row:
 mov ax,[cs:hr]
 cmp ax,[cs:hr1]
 jg .end
 or ax,ax
 js .nrow
 cmp ax,[cs:rows]
 jge .end
 mov cl,COLS
 mul cl
 mov cx,[cs:hc0]
 add ax,cx
 mov si,ax
.col:
 mov [cs:hc],cx
 mov al,[cs:ctype+si]
 or al,al
 jz .ncol
 cmp al,K_BOMB
 ja .ncol
 jb .maybe
.edge:
 mov byte [cs:hres],1
.dmg:
 cmp byte [cs:ghost],0
 jne .ncol
 call damage
 jmp .ncol
.maybe:
 cmp al,1
 je .edge
 call tri_test                   ; AL: 0 daneben, 1 Kante, 2 Schraege, 3 weg
 or al,al
 jz .ncol
 cmp al,1
 je .edge
 cmp al,3
 jne .slope
 cmp byte [cs:hres],0
 jne .ncol
 mov [cs:hres],al
 jmp .ncol
.slope:
 cmp byte [cs:hres],1
 je .dmg
 mov [cs:hres],al
 jmp .dmg
.ncol:
 inc si
 mov cx,[cs:hc]
 inc cx
 cmp cx,[cs:hc1]
 jbe .col
.nrow:
 inc word [cs:hr]
 jmp .row
.end:
 ret

; Dreieck SI (Art AL) gegen die Kugel. Die Schraege steht im Verhaeltnis 3:4:5,
; der Abstand (mal 5) ist also 3*sx*dx + 4*sy*dy. Erhaelt BX, SI.
; Dreieck gegen Kugel: Die Schraege hat das Verhaeltnis 3:4:5, ihr
; Abstand von der Feldmitte laesst sich darum ganzzahlig als
; 3*sx*dx + 4*sy*dy rechnen und mit dem fuenffachen Radius
; vergleichen, ohne Wurzel. Ist die neue Stelle jenseits der
; Schraege, war die alte aber schon dahinter, gilt das als Kante
; statt als Schraege, damit die Kugel nicht im Stein umkehrt.
; Sonst entscheidet das Vorzeichen von slant_dot, ob die Kugel auf
; die Schraege zufliegt (Abprall) oder sich schon entfernt.
; trisx/trisy geben je Dreieckart die Richtung der Aussennormale.
tri_test:
 xor ah,ah
 mov di,ax
 mov al,[cs:trisx+di]
 cbw
 mov [cs:tsx],ax
 mov al,[cs:trisy+di]
 cbw
 mov [cs:tsy],ax
 mov ax,[cs:hc]                  ; Mitte des Feldes
 mov cl,10
 shl ax,cl
 add ax,CWU/2
 mov [cs:tcx],ax
 mov ax,[cs:hr]
 add ax,[cs:shift]
 mov cx,CHU
 mul cx
 add ax,CHU/2
 mov [cs:tcy],ax
 mov ax,[cs:hnx]
 mov dx,[cs:hny]
 call .dist
 jge .none
 mov ax,[cs:bx+B_X]
 mov dx,[cs:bx+B_Y]
 call .dist
 jl .edge                        ; war schon hinter der Schraege: Kante
 mov ax,[cs:tsx]
 mov [cs:hsx],ax
 mov ax,[cs:tsy]
 mov [cs:hsy],ax
 call slant_dot
 or ax,ax
 mov al,2
 js .r
 inc al
.r:
 ret
.none:
 xor al,al
 ret
.edge:
 mov al,1
 ret
.dist:                             ; AX, DX = Punkt; Flags: Abstand gegen Radius
 sub ax,[cs:tcx]
 sub dx,[cs:tcy]
 mov cx,dx
 imul word [cs:tsx]
 mov di,ax
 shl ax,1
 add di,ax
 mov ax,cx
 imul word [cs:tsy]
 shl ax,1
 shl ax,1
 add ax,di
 cmp ax,5*RAD
 ret

; AX = 3*hsx*vx + 4*hsy*vy der Kugel BX
; slant_dot misst, wie stark die Geschwindigkeit in die Schraege
; zeigt (3/4/5-Gewichtung wie bei tri_test). slant spiegelt den
; Vektor an der Schraege: Anteil herausrechnen (6*d/25 und 8*d/25
; sind die verdoppelten Normalenanteile) und abziehen. Die senk-
; rechte Geschwindigkeit wird nie ganz null, damit die Kugel nicht
; endlos waagerecht weiterfliegt; mindestens 8 Einheiten bleiben.
slant_dot:
 mov ax,[cs:bx+B_VX]
 imul word [cs:hsx]
 mov cx,ax
 shl ax,1
 add cx,ax
 mov ax,[cs:bx+B_VY]
 imul word [cs:hsy]
 shl ax,1
 shl ax,1
 add ax,cx
 ret

; Kugel BX an der Schraege spiegeln
slant:
 call slant_dot
 mov di,ax
 shl ax,1
 mov cx,ax
 shl ax,1
 add ax,cx                       ; 6 * d / 25
 cwd
 mov cx,25
 idiv cx
 imul word [cs:hsx]
 sub [cs:bx+B_VX],ax
 mov ax,di
 shl ax,1
 shl ax,1
 shl ax,1                        ; 8 * d / 25
 cwd
 idiv cx
 imul word [cs:hsy]
 mov dx,[cs:bx+B_VY]
 sub dx,ax
 or dx,dx                        ; nie ganz waagerecht fliegen
 js .neg
 cmp dx,8
 jge .ok
 mov dx,8
 jmp .ok
.neg:
 cmp dx,-8
 jle .ok
 mov dx,-8
.ok:
 mov [cs:bx+B_VY],dx
 ret

; Feld SI verliert einen Punkt. Erhaelt BX, SI.
damage:
 mov byte [cs:cfx+si],3
 mov byte [cs:cdirty+si],1
 dec byte [cs:chp+si]
 jz kill
 push si
 mov si,snd_tick
 call play_soft
 pop si
 ret

; Feld SI zerfaellt; eine Bombe reisst ihre acht Nachbarn mit
; Stein zerfaellt: Als Schlange statt Rekursion, weil eine Bombe
; ihre acht Nachbarn mitreisst und diese wieder Bomben sein koennen;
; so bleibt der Stapel klein und jeder Stein zerfaellt genau einmal.
; Nachbarn werden mit Haerte null in die Schlange gestellt, das ist
; zugleich die Markierung steht schon in der Schlange. Punkte gibt
; es je Stein mal Serienlaenge (combo, gedeckelt), der Ton steigt
; mit der Serie ueber die pitch-Tabelle. left zaehlt herunter;
; bei null ist das Level geschafft, geprueft wird das in step_fly.
; kill_effect zeigt Splitter in der Steinfarbe oder die Explosion.
kill:
 push bx
 push si
 mov [cs:kq],si
 mov word [cs:kqh],0
 mov word [cs:kqn],2
.next:
 mov bx,[cs:kqh]
 cmp bx,[cs:kqn]
 jae .end
 mov si,[cs:kq+bx]
 add word [cs:kqh],2
 mov al,[cs:ctype+si]
 mov [cs:ktype],al
 mov byte [cs:ctype+si],0
 mov byte [cs:chp+si],0
 mov byte [cs:cfx+si],0
 mov byte [cs:cdirty+si],1
 dec word [cs:left]
 cmp word [cs:combo],20
 jae .c
 inc word [cs:combo]
.c:
 mov ax,[cs:combo]
 mov cx,10
 mul cx
 add [cs:score],ax
 or byte [cs:huddirty],1
 ; Feld -> Zeile, Spalte
 mov ax,si
 mov cl,COLS
 div cl
 xor cx,cx
 mov cl,ah
 xor ah,ah
 mov [cs:kr],ax
 mov [cs:kc],cx
 call kill_effect
 cmp byte [cs:ktype],K_BOMB
 jne .next
 mov ax,[cs:kr]
 dec ax
 mov [cs:ka],ax
.kr:
 mov ax,[cs:ka]
 or ax,ax
 js .krn
 cmp ax,[cs:rows]
 jge .krn
 mov dx,ax
 add dx,[cs:shift]
 js .krn
 mov cl,COLS
 mul cl
 mov si,ax
 mov cx,[cs:kc]
 dec cx
 mov dx,3
.kc:
 or cx,cx
 js .kcn
 cmp cx,COLS
 jge .kcn
 mov bx,si
 add bx,cx
 mov al,[cs:ctype+bx]
 or al,al
 jz .kcn
 cmp al,K_BOMB
 ja .kcn
 cmp byte [cs:chp+bx],0
 je .kcn                         ; steht schon in der Schlange
 mov byte [cs:chp+bx],0
 mov di,[cs:kqn]
 mov [cs:kq+di],bx
 add word [cs:kqn],2
.kcn:
 inc cx
 dec dx
 jnz .kc
.krn:
 inc word [cs:ka]
 mov ax,[cs:kr]
 inc ax
 cmp [cs:ka],ax
 jle .kr
 jmp .next
.end:
 ; Ton: je laenger die Serie, desto hoeher
 cmp byte [cs:ktype],K_BOMB
 je .q
 mov bx,[cs:combo]
 shl bx,1
 mov ax,[cs:pitch+bx]
 mov [cs:snd_kill],ax
 mov si,snd_kill
 call play_sound
.q:
 pop si
 pop bx
 ret

; Splitter oder Explosion am Feld SI (Zeile kr, Spalte kc)
kill_effect:
 push si
 mov ax,[cs:kc]
 mov cl,5
 shl ax,cl
 mov cx,[cs:kr]
 add cx,[cs:shift]
 mov dx,24
 xchg ax,cx
 push cx
 imul dx
 pop cx
 xchg ax,cx                      ; AX = x, CX = y im Spielfeld
 cmp byte [cs:ktype],K_BOMB
 je .boom
 add ax,FX0-12
 add cx,FY0-12
 mov dl,SP_SHAT0
 mov dh,4
 call effect
 jc .r
 mov al,[cs:ccol+si]
 call color_map
 mov [cs:bx+A_MAP],ax
 jmp .r
.boom:
 add ax,FX0-32
 add cx,FY0-28
 mov dl,SP_BOOM0
 mov dh,4
 call effect
 mov si,snd_boom
 call play_sound
.r:
 pop si
 ret

; AL = Farbe 0-5 -> AX = Farbtabelle
color_map:
 xor ah,ah
 SHL4 ax
 add ax,maps
 ret

; Blitz: alle Steine der Zeile hr / der Spalte hc verlieren einen Punkt
bolt_row:
 mov ax,[cs:hr]
 mov cl,COLS
 mul cl
 mov si,ax
 mov cx,COLS
.l:
 push cx
 mov al,[cs:ctype+si]
 or al,al
 jz .n
 cmp al,K_BOMB
 ja .n
 call damage
.n:
 mov byte [cs:cfx+si],0x14
 mov byte [cs:cdirty+si],1
 pop cx
 inc si
 loop .l
 ret
bolt_col:
 mov si,[cs:hc]
 mov cx,[cs:rows]
 xor dx,dx
.l:
 push cx
 push dx
 add dx,[cs:shift]
 js .n
 mov al,[cs:ctype+si]
 or al,al
 jz .z
 cmp al,K_BOMB
 ja .z
 call damage
.z:
 mov byte [cs:cfx+si],0x24
 mov byte [cs:cdirty+si],1
.n:
 pop dx
 pop cx
 inc dx
 add si,COLS
 loop .l
 ret

; Ziellinie: eine Geisterkugel fliegt voraus, alle 5 Teilschritte ein Punkt
; Ziellinie: Eine Geisterkugel fliegt mit derselben Physik voraus;
; alle fuenf Teilschritte bleibt ein Zielpunkt stehen, die ersten
; groesser, die spaeteren kleiner. Weil ball_sub mit ghost keinen
; Schaden macht und keine Hilfen ausloest, zeigt die Linie den Weg
; des ersten Schusses, ohne das Spiel zu veraendern. Die Punkte
; stehen in den Kugelplaetzen mit Zustand 4 und werden wie Kugeln
; gezeichnet; clear_balls raeumt sie vor dem Schuss wieder weg.
make_dots:
 call clear_balls
 cmp byte [cs:dotson],0
 jne .on
 ret
.on:
 mov bx,[cs:aim]
 shl bx,1
 shl bx,1
 mov ax,[cs:atab+bx]
 mov [cs:vx0],ax
 mov ax,[cs:atab+bx+2]
 mov [cs:vy0],ax
 mov byte [cs:ghost],1
 mov bx,pball
 call new_ball
 mov di,balls
 mov cx,8                         ; der erste liegt etwas vor der Schnauze
.dot:
 push di
.s:
 push cx
 call ball_sub
 pop cx
 jc .end
 loop .s
 pop di
 mov ax,[cs:bx+B_X]
 mov [cs:di+B_X],ax
 mov ax,[cs:bx+B_Y]
 mov [cs:di+B_Y],ax
 mov byte [cs:di+B_ST],4
 mov al,SP_DOT0
 cmp di,balls+NDOTS*BSIZE*2/3
 jb .big
 mov al,SP_DOT1
.big:
 mov [cs:di+B_SPR],al
 add di,BSIZE
 mov cx,5
 cmp di,balls+NDOTS*BSIZE
 jb .dot
 push di
.end:
 pop di
 mov byte [cs:ghost],0
 ret

; Figuren-Hilfen: slot_ptr rechnet Nummer in Adresse um (32 Bytes
; je Figur). clear_slot macht einen Platz frei, laesst aber die
; A_O*-Merker stehen, damit render die alte Stelle noch wegzeichnen
; kann. free_slot sucht im angegebenen Bereich einen freien Platz
; und meldet mit CF, wenn keiner da ist; Effekte fallen dann einfach
; aus, statt eine andere Figur zu verdraengen.
; random ist ein einfacher linearer Zufall (25173/13849 sind die
; ueblichen Konstanten solcher Generatoren; ihre genaue Herkunft
; ist hier nicht belegt) mit Startwert aus dem BIOS-Zaehler.
; rnd_ax macht daraus einen Wert unter einer Grenze. gone laesst
; eine Figur verschwinden; h_stat ist der Behandler fuer Figuren,
; die sich nicht bewegen (Logo).
; ---- Hilfen fuer Figuren
; AL = Nummer -> BX
slot_ptr:
 xor ah,ah
 mov bx,ax
 SHL4 bx
 shl bx,1
 add bx,slots
 ret

; BX = Figur: frei machen; was auf dem Bildschirm steht, bleibt bekannt
clear_slot:
 mov byte [cs:bx+A_TYPE],0
 mov byte [cs:bx+A_ST],1
 mov word [cs:bx+A_T],0
 mov byte [cs:bx+A_SPR],NOSPR
 mov byte [cs:bx+A_MIR],0
 mov word [cs:bx+A_MAP],identity
 mov word [cs:bx+A_CLIP],SH
 ret

; AX = erster Platz, CX = Anzahl -> BX = freier Platz, CF = 1: keiner
free_slot:
 call slot_ptr
.l:
 cmp byte [cs:bx+A_TYPE],0
 je .ok
 add bx,ASIZE
 loop .l
 stc
 ret
.ok:
 call clear_slot
 clc
 ret

random:                              ; -> AX = 0..32767
 push dx
 mov ax,[cs:seed]
 mov dx,25173
 mul dx
 add ax,13849
 mov [cs:seed],ax
 mov al,ah
 mov ah,[cs:seed]
 and ah,0x7f
 pop dx
 ret

; AX = Grenze -> AX = 0..Grenze-1
rnd_ax:
 push dx
 push cx
 mov cx,ax
 call random
 xor dx,dx
 div cx
 mov ax,dx
 pop cx
 pop dx
 ret

gone:
 mov byte [cs:bx+A_TYPE],0
 mov byte [cs:bx+A_SPR],NOSPR
h_stat:
 ret

; Effekt: AX, CX = Ort (Pixel), DL = erstes Bild, DH = Zahl. -> BX, CF
; Effekt anlegen: freier Platz im Effektbereich, Ort von Pixeln in
; Sechzehntel umrechnen, erstes Bild und Bildzahl merken. h_eff
; zeigt je Bild drei Schritte und laesst die Figur danach gehen.
; label ist das aufsteigende Bild am Feld (etwa +1 Kugel); es
; steigt in h_label langsam und verschwindet nach 32 Schritten.
effect:
 push ax
 push cx
 mov ax,S_EFF
 mov cx,S_LABEL-S_EFF
 call free_slot
 pop cx
 pop ax
 jc .r
 mov byte [cs:bx+A_TYPE],T_EFF
 SHL4 ax
 mov [cs:bx+A_X],ax
 SHL4 cx
 mov [cs:bx+A_Y],cx
 mov [cs:bx+A_SPR],dl
 mov al,dl
 xor ah,ah
 mov [cs:bx+A_P],ax
 mov al,dh
 mov [cs:bx+A_Q],ax
 clc
.r:
 ret
h_eff:                               ; je Bild 3 Schritte
 mov ax,[cs:bx+A_T]
 mov cl,3
 div cl
 xor ah,ah
 cmp ax,[cs:bx+A_Q]
 jae gone
 add ax,[cs:bx+A_P]
 mov [cs:bx+A_SPR],al
 ret

; Bild DL steigt am Feld hr, hc auf
label:
 mov ax,S_LABEL
 mov cx,S_LOGO-S_LABEL
 call free_slot
 jc .r
 mov byte [cs:bx+A_TYPE],T_LABEL
 mov [cs:bx+A_SPR],dl
 mov ax,[cs:hc]
 mov cl,9
 shl ax,cl
 add ax,(FX0+5)*16
 mov [cs:bx+A_X],ax
 mov ax,[cs:hr]
 add ax,[cs:shift]
 mov dx,24*16
 mul dx
 add ax,FY0*16
 mov [cs:bx+A_Y],ax
.r:
 ret
h_label:
 sub word [cs:bx+A_Y],12
 cmp word [cs:bx+A_T],32
 jae gone
 ret

h_twk:
 mov si,[cs:clk]
 shr si,1
 shr si,1
 add si,[cs:bx+A_P]
 and si,31
 mov al,NOSPR
 cmp si,5
 jae .set
 mov al,[cs:twktab+si]
.set:
 mov [cs:bx+A_SPR],al
 ret

h_torch:
 mov ax,[cs:clk]
 shr ax,1
 shr ax,1
 add ax,[cs:bx+A_P]
 xor dx,dx
 mov cx,3
 div cx
 mov al,dl
 add al,SP_TOR0
 mov [cs:bx+A_SPR],al
 ret

; Katze: blinzelt, winkt beim Sieg und ab und zu so
h_cat:
 mov al,SP_CAT0
 mov cx,[cs:clk]
 cmp byte [cs:mode],M_WIN
 je .wave
 mov dx,cx
 and dx,0x1ff
 cmp dx,0x1c0
 jae .wave
 and cx,127
 cmp cx,5
 jae .set
 inc al
 jmp .set
.wave:
 test cl,8
 jz .set
 mov al,SP_CAT2
.set:
 mov [cs:bx+A_SPR],al
 ret

; Gespenst: taucht hinter der Fensterbank auf und wieder ab. A_Q = Hoehe 0..38
; Gespenst: Taucht hinter der Fensterbank auf und wieder ab;
; A_Q ist die Hoehe ueber der Bank. Beim Sieg und bei Niederlage
; bleibt es oben und schaut zu. Kurz zeigt es das Buh-Gesicht.
; Die Zeitrechnung mit Versatz 300 macht seinen Rhythmus unab-
; haengig von den anderen Figuren; die genauen Schwellen sind
; von Hand gewaehlte Spielwerte ohne weitere Belegung.
h_ghost:
 mov cx,[cs:clk]
 add cx,300
 and cx,0x3ff
 mov ax,[cs:bx+A_Q]
 cmp byte [cs:mode],M_WIN
 jae .up                         ; beim Sieg und beim Verlieren schaut es zu
 cmp cx,0x240
 jae .down
.up:
 cmp ax,38
 jae .show
 inc ax
 jmp .show
.down:
 or ax,ax
 jz .show
 dec ax
.show:
 mov [cs:bx+A_Q],ax
 neg ax
 add ax,98
 SHL4 ax
 mov [cs:bx+A_Y],ax
 mov al,SP_GH0
 test cx,16
 jz .s
 mov al,SP_GH2
.s:
 mov dx,cx
 and dx,0xff
 cmp dx,24
 jae .set
 mov al,SP_GH1                   ; "Buh!"
.set:
 mov [cs:bx+A_SPR],al
 ret

; Fledermaus: fliegt ab und zu quer ueber den Himmel. A_P = Wartezeit
h_bat:
 cmp word [cs:bx+A_P],0
 je .fly
 dec word [cs:bx+A_P]
 jnz .r
 mov ax,110
 call rnd_ax
 add ax,30
 SHL4 ax
 mov [cs:bx+A_Q],ax
 mov word [cs:bx+A_VX],40
 mov word [cs:bx+A_X],(FX0)*16
 call random
 test al,1
 jz .r
 mov word [cs:bx+A_VX],-40
 mov word [cs:bx+A_X],(FX0+COLS*32-30)*16
.r:
 ret
.fly:
 mov ax,[cs:bx+A_X]
 add ax,[cs:bx+A_VX]
 cmp ax,FX0*16
 jl .home
 cmp ax,(FX0+COLS*32-30)*16
 jg .home
 mov [cs:bx+A_X],ax
 mov si,[cs:bx+A_T]
 shr si,1
 and si,15
 mov al,[cs:bobtab+si]
 cbw
 shl ax,1
 add ax,[cs:bx+A_Q]
 mov [cs:bx+A_Y],ax
 mov al,SP_BAT0
 test byte [cs:bx+A_T],4
 jz .s
 inc al
.s:
 mov [cs:bx+A_SPR],al
 ret
.home:
 mov byte [cs:bx+A_SPR],NOSPR
 mov ax,500
 call rnd_ax
 add ax,300
 mov [cs:bx+A_P],ax
 ret

; Funki: AL = Bild, AH = gespiegelt
; Funki: Bild und Spiegelung je nach Zustand. Zielen und Fliegen:
; schaut in Zielrichtung, Maul auf, solange noch Kugeln abzufeuern
; sind, sonst Blinzeln. Laufen: zwei Schrittbilder, gespiegelt je
; nach Richtung. Titel und Sieg: Huepfen, Niederlage: traurig.
; Sein Ort folgt lx, der Schussposition; die Umrechnung von
; Zweiunddreissigstel in Sechzehntel und der Versatz FX0-32 setzen
; die Schnauze an die Spielfeldkante, von der die Kugeln starten.
; Die Winkelgrenzen 104/208 trennen Aufwaerts- und Seitenblick;
; es sind von Hand gewaehlte Bildwechsel ohne weitere Belegung.
h_drag:
 mov cx,[cs:clk]
 xor ah,ah
 mov dl,[cs:mode]
 cmp dl,M_AIM
 je .aim
 cmp dl,M_FLY
 je .aim
 cmp dl,M_MOVE
 je .move
 cmp dl,M_LOST
 je .sad
 ; Titel, Sieg: er huepft
 mov al,SP_DH0
 cmp dl,M_TITLE
 jne .hop
 test cl,0x60
 jz .hop
 mov al,SP_DH1
 jmp .pos
.hop:
 test cl,8
 jz .pos
 mov al,SP_DH1
 jmp .pos
.sad:
 mov al,SP_DS
 jmp .pos
.move:
 mov al,SP_DW0
 mov dx,[cs:newx]
 cmp dx,[cs:lx]
 jge .w
 mov ah,1
.w:
 test cl,4
 jz .pos
 inc al                          ; SP_DW1
 jmp .pos
.aim:
 mov dx,[cs:aim]
 mov al,SP_DU0
 cmp dx,104
 jae .a1
 mov ah,1
 jmp .side
.a1:
 cmp dx,208
 jbe .mouth
.side:
 mov al,SP_DR0
.mouth:
 cmp byte [cs:mode],M_FLY
 jne .blink
 cmp word [cs:tofire],0
 je .blink
 inc al                          ; Maul auf
 jmp .pos
.blink:
 cmp al,SP_DU0
 jne .pos
 and cl,127
 cmp cl,5
 jae .pos
 mov al,SP_DUB
.pos:
 mov [cs:bx+A_SPR],al
 mov [cs:bx+A_MIR],ah
 mov ax,[cs:lx]
 shr ax,1                        ; 1/32 -> 1/16
 add ax,(FX0-32)*16
 mov [cs:bx+A_X],ax
 ret

; Ton ueber den PC-Lautsprecher (Zeitgeber 2): Eine Folge aus
; Teiler und Dauer in Schritten, Null am Ende. play_sound startet
; eine Folge und verdraengt die laufende, play_soft nur, wenn gerade
; nichts klingt (Trefferton). sound_step zaehlt die Dauer im Tick
; herunter und schaltet den naechsten Ton an die Ports 43h/42h/61h;
; sound_off stellt den Lautsprecher ab. Ist der Ton aus, startet
; gar nichts. Die Folgen selbst stehen bei den Daten (TON-Makro).
; ---------------------------------------------------------------- Ton
; wie play_sound, aber nur, wenn gerade nichts anderes klingt
play_soft:
 cmp word [cs:sndptr],0
 jne .r
 jmp play_sound
.r:
 ret

; SI = Folge aus (Teiler, Schritte), 0 = Ende
play_sound:
 cmp byte [cs:soundon],0
 je .r
 mov [cs:sndptr],si
 mov byte [cs:sndt],0
.r:
 ret

sound_step:
 cmp word [cs:sndptr],0
 je .r
 cmp byte [cs:sndt],0
 je .next
 dec byte [cs:sndt]
 jnz .r
.next:
 mov si,[cs:sndptr]
 mov bx,[cs:si]
 or bx,bx
 jz sound_off
 mov al,[cs:si+2]
 mov [cs:sndt],al
 add word [cs:sndptr],3
 mov al,0xb6
 out 0x43,al
 mov al,bl
 out 0x42,al
 mov al,bh
 out 0x42,al
 in al,0x61
 or al,3
 out 0x61,al
 mov byte [cs:beeping],1
.r:
 ret

sound_off:
 mov word [cs:sndptr],0
 cmp byte [cs:beeping],0
 je .r
 mov byte [cs:beeping],0
 in al,0x61
 and al,0xfc
 out 0x61,al
.r:
 ret

; Zeichnen: Ausserhalb einer Draw-Nachricht braucht das Programm
; einen eigenen GState; begin_direct holt ihn ueber die Vis-
; Nachricht, gs_begin prueft vorher Fenster und layout und merkt
; das Objekt, gs_end gibt den GState frei und stellt es wieder her.
; Ohne Fenster meldet gs_begin CF und der Tick zeichnet nichts.
; win_bounds stellt den Ursprung auf 0,0 und merkt die Fenster-
; groesse; layout waehlt einfach oder doppelt gross und zentriert
; die Landschaft, bei zu niedrigem Fenster wird der Himmel oben
; abgeschnitten statt die Leiste zu verlieren.
; ---------------------------------------------------------------- Zeichnen
; GState ausserhalb von MSG_VIS_DRAW; CF = 1: kein Fenster
begin_direct:
 push si
 push bp
 mov bx,VIS_RES
 KCALL 150
 mov si,VIS_CHUNK
 mov ax,0x2063                   ; MSG_VIS_VUP_CREATE_GSTATE
 mov di,0x8080
 KCALL 169
 mov di,bp
 pop bp
 pop si
 or di,di
 jz .no
 clc
 ret
.no:
 stc
 ret

gs_begin:
 cmp word [V_WIN],0
 je .no
 cmp byte [cs:laid],0
 je .no
 mov ax,[V_ODS]
 mov [cs:sv_ods],ax
 mov ax,[V_OSI]
 mov [cs:sv_osi],ax
 call begin_direct
 jc .back
 call win_bounds
 clc
 ret
.back:
 call gs_restore
.no:
 stc
 ret

gs_end:
 mov di,[cs:gstate]
 KCALL 212                       ; GrDestroyState
gs_restore:
 mov ax,[cs:sv_ods]
 mov [V_ODS],ax
 mov ax,[cs:sv_osi]
 mov [V_OSI],ax
 ret

; DI = GState: Ursprung des Fensters auf 0,0; Groesse -> vw, vh
win_bounds:
 mov [cs:gstate],di
 push di
 KCALL 440                       ; GrGetWinBounds
 pop di
 push ax
 push bx
 push cx
 push dx
 mov si,ax
 or si,bx
 jz .not
 mov dx,ax
 xor cx,cx
 xor ax,ax
 push di
 KCALL 310                       ; GrApplyTranslation
 pop di
.not:
 pop dx
 pop cx
 pop bx
 pop ax
 sub cx,ax
 sub dx,bx
 inc cx
 inc dx
 mov [cs:vw],cx
 mov [cs:vh],dx
 ret

; einfach oder doppelt gross, in der Mitte des Fensters
layout:
 mov word [cs:scale],1
 mov cx,SW
 mov dx,SH+HUDH
 cmp word [cs:vw],SW*2
 jl .s
 cmp word [cs:vh],(SH+HUDH)*2
 jl .s
 inc word [cs:scale]
 shl cx,1
 shl dx,1
.s:
 mov ax,[cs:vw]
 sub ax,cx
 jns .x
 xor ax,ax
.x:
 shr ax,1
 mov [cs:ox0],ax
 mov ax,[cs:vh]
 sub ax,dx
 js .y                           ; zu niedrig: der Himmel wird abgeschnitten
 shr ax,1
.y:
 mov [cs:oy0],ax
 mov byte [cs:laid],1
 ret

paint_all:
 mov byte [cs:full],0
 ; Rand
 mov al,1
 call set_area
 xor ax,ax
 xor bx,bx
 mov cx,[cs:vw]
 mov dx,[cs:oy0]
 or dx,dx
 jle .n1
 call fill_rect
.n1:
 mov cx,[cs:ox0]
 jcxz .n2
 xor ax,ax
 xor bx,bx
 mov dx,[cs:vh]
 call fill_rect
.n2:
 mov ax,SW
 mov bx,0
 call to_screen
 cmp ax,[cs:vw]
 jge .n3
 xor bx,bx
 mov cx,[cs:vw]
 mov dx,[cs:vh]
 call fill_rect
.n3:
 xor ax,ax
 mov bx,SH+HUDH
 call to_screen
 cmp bx,[cs:vh]
 jge .n4
 xor ax,ax
 mov cx,[cs:vw]
 mov dx,[cs:vh]
 call fill_rect
.n4:
 ; alles gilt als gezeichnet
 mov bx,slots
.l:
 call remember
 add bx,ASIZE
 cmp bx,SLOT(NS)
 jb .l
 mov bx,balls
.b:
 call ball_pos
 mov [cs:bx+B_OX],ax
 mov [cs:bx+B_OY],dx
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .b
 call clean_cells
 xor ax,ax
 xor bx,bx
 mov cx,SW
 mov dx,SH
 call draw_rect
 mov byte [cs:huddirty],0x8f
 call paint_hud
 cmp byte [cs:panelon],0
 je .r
 jmp paint_panel
.r:
 ret

clean_cells:
 mov byte [cs:fielddirty],0
 xor di,di
.l:
 mov byte [cs:cdirty+di],0
 inc di
 cmp di,NC
 jb .l
 ret

; BX = Figur -> AX = x, DX = y, CX = Breite, SI = Hoehe; CF = 1: unsichtbar
slot_rect:
 mov al,[cs:bx+A_SPR]
 cmp al,NOSPR
 je .no
 xor ah,ah
 shl ax,1
 mov si,ax
 mov si,[cs:sprtab+si]
 xor cx,cx
 mov cl,[cs:si]
 mov al,[cs:si+1]
 xor ah,ah
 mov si,ax
 mov dx,[cs:bx+A_Y]
 SAR4 dx
 mov ax,[cs:bx+A_CLIP]
 sub ax,dx
 jle .no
 cmp ax,si
 jge .full
 mov si,ax
.full:
 mov ax,[cs:bx+A_X]
 SAR4 ax
 clc
 ret
.no:
 stc
 ret

; Figur BX: ihr jetziges Aussehen als gezeichnet merken
remember:
 call slot_rect
 jnc .v
 xor cx,cx
.v:
 mov [cs:bx+A_OX],ax
 mov [cs:bx+A_OY],dx
 mov [cs:bx+A_OW],cx
 mov [cs:bx+A_OH],si
 mov ax,[cs:bx+A_SPR]            ; und A_MIR
 mov [cs:bx+A_OSPR],ax
 ret

; Alles, was sich geaendert hat, neu zeichnen
; Nur Geaendertes zeichnen: Sinkt die Mauer, wird das ganze
; Spielfeld neu zusammengesetzt; sonst nur die als geaendert
; markierten Felder. Dann die Figuren ueber render und die Kugeln:
; Alte und neue Stelle werden in ein Rechteck gefasst, wenn sie nah
; beieinander liegen, sonst einzeln gezeichnet. NOX heisst: Die
; Kugel war oder ist unsichtbar, dann genuegt eine Stelle.
; Jedes Rechteck wird im Speicher neu zusammengesetzt (compose),
; darum flackert nichts und nichts hinterlaesst Spuren.
render_all:
 cmp byte [cs:fielddirty],0
 je .cells
 call clean_cells
 mov ax,FX0                      ; die Mauer sinkt: ganzes Spielfeld
 mov bx,0
 mov cx,FX0+COLS*32
 mov dx,DRAGY
 call draw_rect
 jmp .fig
.cells:
 xor di,di
.c:
 cmp di,[cs:ncell]
 jae .fig
 cmp byte [cs:cdirty+di],0
 je .n
 mov byte [cs:cdirty+di],0
 push di
 mov ax,di
 mov cl,COLS
 div cl
 xor cx,cx
 mov cl,ah
 xor ah,ah
 add ax,[cs:shift]
 js .off
 mov dx,24
 mul dx
 add ax,FY0
 add ax,[cs:yoff]
 mov bx,ax
 mov ax,cx
 mov cl,5
 shl ax,cl
 add ax,FX0
 mov cx,ax
 add cx,32
 mov dx,bx
 add dx,24
 call draw_rect
.off:
 pop di
.n:
 inc di
 jmp .c
.fig:
 call render
; Kugeln und Zielpunkte
 mov bx,balls
.b:
 call ball_pos                   ; AX, DX
 cmp ax,[cs:bx+B_OX]
 jne .chg
 cmp ax,NOX
 je .bn
 cmp dx,[cs:bx+B_OY]
 je .bn
.chg:
 mov cx,[cs:bx+B_OX]
 mov si,[cs:bx+B_OY]
 mov [cs:bx+B_OX],ax
 mov [cs:bx+B_OY],dx
 push bx
 cmp cx,NOX
 je .one
 cmp ax,NOX
 je .old
 mov di,ax                       ; nah beieinander: ein Rechteck
 sub di,cx
 add di,28
 cmp di,56
 ja .two
 mov di,dx
 sub di,si
 add di,28
 cmp di,56
 ja .two
 cmp ax,cx
 jle .m1
 xchg ax,cx
.m1:
 cmp dx,si
 jle .m2
 xchg dx,si
.m2:
 mov bx,dx
 mov dx,si
 add cx,10
 add dx,10
 call draw_rect
 jmp .bd
.two:
 push ax
 push dx
 mov ax,cx
 mov dx,si
 call .spot
 pop dx
 pop ax
 jmp .one
.old:
 mov ax,cx
 mov dx,si
.one:
 call .spot
.bd:
 pop bx
.bn:
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .b
 ret
.spot:                             ; 10 x 10 ab AX, DX
 mov bx,dx
 mov cx,ax
 add cx,10
 add dx,10
 jmp draw_rect

; BX = Kugel -> AX, DX = linke obere Ecke (Pixel), AX = NOX: unsichtbar
; Kugelort in Pixeln und Bildwahl: Fliegende Kugeln wechseln ihr
; Bild nach dem Ort, nicht nach der Zeit; gleiche Stelle ergibt
; gleiches Bild, sonst wuerde render sie staendig neu zeichnen.
; Geladene und freie Kugeln sind unsichtbar (NOX), Zielpunkte
; behalten ihr Punktbild. Der Versatz -5 zentriert das 10-Punkte-
; Bild auf dem Kugelmittelpunkt.
ball_pos:
 mov al,[cs:bx+B_ST]
 or al,al
 jz .no
 cmp al,2
 je .no
 cmp al,4
 je .dot
 mov ax,[cs:bx+B_X]              ; Kugel: flackert im Flug (haengt nur vom
 add ax,[cs:bx+B_Y]              ; Ort ab: gleiche Stelle = gleiches Bild)
 mov cl,9
 shr ax,cl
 and al,1
 add al,SP_BALL0
 mov [cs:bx+B_SPR],al
.dot:
 mov ax,[cs:bx+B_X]
 mov cl,5
 shr ax,cl
 add ax,FX0-5
 mov dx,[cs:bx+B_Y]
 shr dx,cl
 add dx,FY0-5
 ret
.no:
 mov ax,NOX
 xor dx,dx
 ret

; Alle Figuren, die sich geaendert haben, neu zeichnen
; Figuren vergleichen: Unveraenderte werden uebersprungen. Neue
; werden an ihrer Stelle gezeichnet, verschwundene an der alten
; weggezeichnet, bewegte in einem gemeinsamen Rechteck aus alter
; und neuer Stelle oder, wenn weit auseinander, an beiden Stellen
; einzeln. remember wird vor dem Zeichnen auf den neuen Stand
; gesetzt, damit der naechste Vergleich stimmt, auch wenn das
; Zeichnen die Tafel ausspart. Die Schwellen 40/80 begrenzen, wie
; gross ein gemeinsames Rechteck werden darf; darueber sind zwei
; kleine Rechtecke weniger Arbeit. Genaue Herkunft nicht belegt.
render:
 mov bx,slots
.l:
 call slot_rect
 jnc .vis
 cmp word [cs:bx+A_OW],0
 je .n                           ; war und ist unsichtbar
 xor cx,cx
.vis:
 or cx,cx
 jnz .there
 jmp .old
.there:
 cmp word [cs:bx+A_OW],0
 je .new
 mov di,[cs:bx+A_SPR]
 cmp di,[cs:bx+A_OSPR]
 jne .chg
 cmp ax,[cs:bx+A_OX]
 jne .chg
 cmp dx,[cs:bx+A_OY]
 jne .chg
 cmp si,[cs:bx+A_OH]
 je .n
.chg:
 ; weit auseinander: beide Stellen einzeln
 mov di,ax
 sub di,[cs:bx+A_OX]
 add di,40
 cmp di,80
 ja .both
 mov di,dx
 sub di,[cs:bx+A_OY]
 add di,40
 cmp di,80
 ja .both
 ; gemeinsames Rechteck
 add cx,ax                       ; CX, SI = rechts, unten
 add si,dx
 mov di,[cs:bx+A_OX]
 cmp ax,di
 jle .u1
 mov ax,di
.u1:
 add di,[cs:bx+A_OW]
 cmp cx,di
 jge .u2
 mov cx,di
.u2:
 mov di,[cs:bx+A_OY]
 cmp dx,di
 jle .u3
 mov dx,di
.u3:
 add di,[cs:bx+A_OH]
 cmp si,di
 jge .u4
 mov si,di
.u4:
 push bx
 push ax
 push dx
 push cx
 push si
 call remember
 pop dx
 pop cx
 pop bx
 pop ax
 call draw_rect
 pop bx
 jmp .n
.new:
 push bx
 call remember
 call draw_old
 pop bx
 jmp .n
.old:
 push bx
 call .oldpos
 call remember_only
 pop bx
 jmp .n
.both:
 push bx
 call .oldpos
 pop bx
 push bx
 call remember
 call draw_old
 pop bx
.n:
 add bx,ASIZE
 cmp bx,SLOT(NS)
 jae .r
 jmp .l
.r:
 ret
.oldpos:
 push bx
 call draw_old
 pop bx
 ret
remember_only:
 jmp remember

; Gemerktes Rechteck der Figur BX zeichnen
draw_old:
 mov ax,[cs:bx+A_OX]
 mov cx,ax
 add cx,[cs:bx+A_OW]
 mov dx,[cs:bx+A_OY]
 mov si,dx
 add dx,[cs:bx+A_OH]
 mov bx,si

; AX, BX, CX, DX = links, oben, rechts, unten (ausschliesslich) in der
; Landschaft: zuschneiden, die Tafel aussparen, zeichnen
; Rechteck zeichnen: erst auf die Landschaft zuschneiden und auf
; gerade x-Grenzen runden (die 4-Bit-Bitmap packt zwei Punkte je
; Byte), dann die Tafel aussparen, indem das Rechteck in die Teile
; darueber, darunter, links und rechts zerlegt wird. So bleibt die
; Tafel stehen, waehrend dahinter das Spiel weiterlaeuft.
; tiles zerlegt jeden Teil in Stuecke von hoechstens MAXR mal MAXR,
; weil der Teilbild-Speicherblock nicht groesser ist.
draw_rect:
 or ax,ax
 jns .c1
 xor ax,ax
.c1:
 or bx,bx
 jns .c2
 xor bx,bx
.c2:
 cmp cx,SW
 jle .c3
 mov cx,SW
.c3:
 cmp dx,SH
 jle .c4
 mov dx,SH
.c4:
 cmp ax,cx
 jge .r
 cmp bx,dx
 jge .r
 and ax,0xfffe
 inc cx
 and cx,0xfffe
 cmp byte [cs:panelon],0
 je tiles
 cmp cx,PX0
 jle tiles
 cmp ax,PX1
 jge tiles
 cmp dx,PY0
 jle tiles
 cmp bx,PY1
 jge tiles
 cmp bx,PY0                      ; darueber
 jge .p1
 push ax
 push cx
 push dx
 mov dx,PY0
 call tiles
 pop dx
 pop cx
 pop ax
 mov bx,PY0
.p1:
 cmp dx,PY1                      ; darunter
 jle .p2
 push ax
 push bx
 push cx
 mov bx,PY1
 call tiles
 pop cx
 pop bx
 pop ax
 mov dx,PY1
.p2:
 cmp ax,PX0                      ; links
 jge .p3
 push bx
 push cx
 push dx
 mov cx,PX0
 call tiles
 pop dx
 pop cx
 pop bx
.p3:
 cmp cx,PX1                      ; rechts
 jle .r
 mov ax,PX1
 jmp tiles
.r:
 ret

; in Stuecken von hoechstens MAXR x MAXR
tiles:
 mov [cs:tl0],ax
 mov [cs:reg_y],bx
 mov [cs:tl1],cx
 mov [cs:tl2],dx
.row:
 mov ax,[cs:tl2]
 sub ax,[cs:reg_y]
 jle .r
 cmp ax,MAXR
 jle .h
 mov ax,MAXR
.h:
 mov [cs:chh],ax
 mov ax,[cs:tl0]
 mov [cs:reg_x],ax
.col:
 mov ax,[cs:tl1]
 sub ax,[cs:reg_x]
 jle .next
 cmp ax,MAXR
 jle .w
 mov ax,MAXR
.w:
 mov [cs:cw],ax
 call compose
 add word [cs:reg_x],MAXR
 jmp .col
.next:
 add word [cs:reg_y],MAXR
 jmp .row
.r:
 ret

; Ausschnitt reg_x, reg_y, cw x chh zusammensetzen und zeichnen
; Teilbild zusammensetzen: Hintergrund auspacken, Figuren hinter
; den Steinen, dann die Mauerfelder, dann Figuren davor und die
; Kugeln, alles in O_COMP mit einem Byte je Punkt. pack macht
; daraus die 4-Bit-Bitmap in O_BMP (bei doppelter Groesse wird
; jeder Punkt doppelt breit und jede Zeile zweimal geschrieben),
; blit zeichnet sie mit einem GrDrawBitmap an die Fensterstelle.
; Diese Reihenfolge ist die Malreihenfolge des ganzen Spiels.
compose:
 push es
 mov es,[cs:gseg]
 cld
 call put_bg
 mov bx,slots
.l:
 cmp byte [cs:bx+A_SPR],NOSPR
 je .n
 call put_slot
.n:
 add bx,ASIZE
 cmp bx,SLOT(S_FG)
 jb .l
 push bx
 call put_cells
 pop bx
.f:
 cmp byte [cs:bx+A_SPR],NOSPR
 je .fn
 call put_slot
.fn:
 add bx,ASIZE
 cmp bx,SLOT(NS)
 jb .f
 call put_balls
 call pack
 pop es
blit:
 mov ax,[cs:reg_x]
 mov bx,[cs:reg_y]
 call to_screen
 mov di,[cs:gstate]
 push ds
 push di
 mov ds,[cs:gseg]
 mov si,O_BMP
 xor dx,dx
 xor cx,cx
 KCALL 326                       ; GrDrawBitmap
 pop di
 pop ds
 ret

; AX, BX: Spielfeld -> Fenster
to_screen:
 cmp word [cs:scale],1
 je .s
 shl ax,1
 shl bx,1
.s:
 add ax,[cs:ox0]
 add bx,[cs:oy0]
 ret

; Die Felder der Mauer, die den Ausschnitt beruehren
; Mauerfelder in den Ausschnitt malen: Nur Spalten und Zeilen, die
; den Ausschnitt beruehren, werden angesehen. Die Zeilenrechnung
; mit +24 haelt alle Werte positiv, obwohl die Mauer oben aus dem
; Feld ragen kann. Am Ende malt der Balken oben ueber die Mauer,
; damit Steine nicht in den Himmel ragen, wenn sie sinken.
put_cells:
 cmp word [cs:rows],0
 je .r
 mov ax,[cs:reg_x]               ; Spalten pc0..pc1
 sub ax,FX0
 cmp ax,COLS*32
 jge .r
 mov cx,ax
 add cx,[cs:cw]
 jle .r
 or ax,ax
 jns .x0
 xor ax,ax
.x0:
 dec cx
 cmp cx,COLS*32
 jl .x1
 mov cx,COLS*32-1
.x1:
 mov dx,cx
 mov cl,5
 shr ax,cl
 shr dx,cl
 mov [cs:pc0],ax
 mov [cs:pc1],dx
 mov ax,[cs:reg_y]               ; Zeilen; +24 haelt alles positiv
 sub ax,FY0-24
 sub ax,[cs:yoff]
 jns .y0
 xor ax,ax
.y0:
 mov cl,24
 div cl
 xor ah,ah
 dec ax                          ; sichtbare Zeile
 mov [cs:pr],ax
.row:
 mov ax,[cs:pr]
 mov cx,24
 imul cx
 add ax,FY0
 add ax,[cs:yoff]
 mov [cs:py],ax
 sub ax,[cs:reg_y]
 cmp ax,[cs:chh]
 jge .beam
 mov ax,[cs:pr]
 sub ax,[cs:shift]
 js .nrow
 cmp ax,[cs:rows]
 jge .beam
 mov cl,COLS
 mul cl
 mov cx,[cs:pc0]
 add ax,cx
 mov di,ax
.col:
 push cx
 push di
 mov ax,cx
 mov cl,5
 shl ax,cl
 add ax,FX0
 mov [cs:px],ax
 call put_cell
 pop di
 pop cx
 inc di
 inc cx
 cmp cx,[cs:pc1]
 jbe .col
.nrow:
 inc word [cs:pr]
 jmp .row
.beam:                              ; der Balken oben verdeckt die Mauer
 mov ax,FY0
 sub ax,[cs:reg_y]
 jle .r
 cmp ax,[cs:chh]
 jbe .bh
 mov ax,[cs:chh]
.bh:
 push word [cs:chh]
 mov [cs:chh],ax
 call put_bg
 pop word [cs:chh]
.r:
 ret

; Feld DI bei px, py
; Ein Feld malen: leer gar nicht, Flaemmchen und Blitze als zwei
; wechselnde Bilder, Bombe mit Zuendschnur-Bildwechsel und weisser
; Zahl, Stein oder Dreieck in seiner Farbe mit Haertezahl.
; Beim Dreieck sitzt die Zahl in der dicken Ecke, gespiegelt je
; nach Art. Risse erscheinen ab zwei Dritteln und einem Drittel
; der Anfangshaerte. Blinkt ein Stein nach einem Treffer, wird er
; weiss und seine Zahl schwarz, sonst umgekehrt je nach Farbe.
; Darueber liegt gegebenenfalls der laufende Blitz als Strich.
; Die Bildnummern stehen in artdef.inc (erzeugt).
put_cell:
 mov al,[cs:cfx+di]
 mov [cs:pfx],al
 mov al,[cs:ctype+di]
 or al,al
 jnz .some
 jmp .over
.some:
 cmp al,K_BOMB
 jb .stone
 je .bomb
 mov ah,[cs:clk]                 ; Flaemmchen, Blitze: zwei Bilder
 SHR4 ah
 and ah,1
 mov cl,SP_FLAM0
 cmp al,K_FLAM
 je .two
 mov cl,SP_ZIGH0
 cmp al,K_ZH
 je .two
 mov cl,SP_ZIGV0
.two:
 add cl,ah
 mov al,cl
 xor ah,ah
 mov si,identity
 call .put
 jmp .over
.bomb:
 mov al,[cs:clk]
 SHR4 al
 and al,1
 add al,SP_BOMB0
 mov si,identity
 call .flash
 xor ah,ah
 call .put
 mov word [cs:dxm],15
 mov word [cs:dyo],10
 mov si,digwhite
 jmp .num
.stone:
 push ax
 mov al,[cs:ccol+di]
 call color_map
 mov si,ax
 pop ax
 call .flash
 mov cl,al
 mov word [cs:dxm],15
 mov word [cs:dyo],7
 mov al,SP_BRICK
 xor ah,ah
 cmp cl,1
 je .body
 mov word [cs:dxm],10            ; Dreieck: Zahl in die dicke Ecke
 mov word [cs:dyo],12
 mov al,SP_TRID
 cmp cl,4
 jb .low
 mov al,SP_TRIU
 mov word [cs:dyo],3
.low:
 test cl,1
 jz .body
 inc ah                          ; 3 und 5: gespiegelt
 mov word [cs:dxm],22
.body:
 push cx
 call .put
 pop cx
 cmp cl,1
 jne .nocrack
 mov al,[cs:chp+di]              ; Risse ab zwei Dritteln und einem Drittel
 mov ah,[cs:cmax+di]
 mov cl,al
 shl al,1
 jc .nocrack
 add al,cl
 jc .nocrack
 cmp al,ah
 ja .c1
 mov al,SP_CR1
 jmp .cr
.c1:
 shl ah,1
 jc .c2
 cmp al,ah
 ja .nocrack
.c2:
 mov al,SP_CR0
.cr:
 xor ah,ah
 call .put
.nocrack:
 mov si,digblack
 cmp byte [cs:ccol+di],4
 jb .num
 mov si,digwhite
 test byte [cs:pfx],15
 jz .num
 cmp byte [cs:pfx],15
 ja .num
 mov si,digblack                 ; beim Blinken ist der Stein weiss
.num:
 mov [cs:dmap],si
 xor ax,ax
 mov al,[cs:chp+di]
 call put_num
.over:
 mov al,[cs:pfx]
 cmp al,0x10
 jb .r
 mov ah,al
 shr ah,1
 and ah,1
 test al,0x20
 mov al,SP_ZAPV
 jnz .z
 mov al,SP_ZAPH
.z:
 mov si,identity
.put:                               ; Bild AL, gespiegelt AH, Farben SI
 push di
 push si
 mov cx,[cs:px]
 mov dx,[cs:py]
 call put_spr
 pop si
 pop di
.r:
 ret
.flash:                             ; blinkt der Stein gerade?
 cmp byte [cs:pfx],0
 je .r
 cmp byte [cs:pfx],15
 ja .r
 mov si,mapflash
 ret

; Zahl AX, Mitte dxm, Oberkante dyo im Feld px, py, Farben dmap
put_num:
 mov byte [cs:numn],0
 mov bl,10
.d:
 div bl                          ; AL = Rest der Zahl, AH = Ziffer
 mov cl,[cs:numn]
 xor ch,ch
 mov si,cx
 mov [cs:numbuf+si],ah
 inc byte [cs:numn]
 xor ah,ah
 or al,al
 jnz .d
 mov cl,[cs:numn]
 xor ch,ch
 mov ax,cx                       ; je Ziffer 6 Pixel
 add ax,cx
 add ax,cx
 mov dx,[cs:px]
 add dx,[cs:dxm]
 sub dx,ax
 inc dx
 mov si,cx
.p:
 dec si
 push si
 push dx
 mov al,[cs:numbuf+si]
 add al,SP_N0
 xor ah,ah
 mov cx,dx
 mov dx,[cs:py]
 add dx,[cs:dyo]
 mov si,[cs:dmap]
 call put_spr
 pop dx
 pop si
 add dx,6
 or si,si
 jnz .p
 ret

; Bild AL, AH = gespiegelt, bei CX, DX (Pixel), Farbtabelle SI
put_spr:
 mov bx,tmpslot
 mov [cs:bx+A_SPR],al
 mov [cs:bx+A_MIR],ah
 mov [cs:bx+A_MAP],si
 SHL4 cx
 SHL4 dx
 mov [cs:bx+A_X],cx
 mov [cs:bx+A_Y],dx
 jmp put_slot

; Kugeln und Zielpunkte im Ausschnitt
put_balls:
 mov bx,balls
.l:
 mov ax,[cs:bx+B_OX]             ; render_all hat die neue Stelle gemerkt,
 cmp byte [cs:bx+B_ST],0         ; bei noch nicht gezeichneten zaehlt B_X
 je .n
 call ball_pos
 cmp ax,NOX
 je .n
 mov cx,ax
 sub ax,[cs:reg_x]
 cmp ax,[cs:cw]
 jge .n
 cmp ax,-10
 jle .n
 mov ax,dx
 sub ax,[cs:reg_y]
 cmp ax,[cs:chh]
 jge .n
 cmp ax,-10
 jle .n
 push bx
 mov al,[cs:bx+B_SPR]
 cmp al,SP_DOT0
 jb .b
 add cx,3                        ; Punkte sind kleiner
 add dx,3
.b:
 xor ah,ah
 mov si,identity
 call put_spr
 pop bx
.n:
 add bx,BSIZE
 cmp bx,balls+MAXB*BSIZE
 jb .l
 ret

; Hintergrund in O_COMP auspacken (Format: tools/make_art.py)
; Hintergrund auspacken: Je Zeile eine Laufliste in bg.bin; jeder
; Lauf ist Laenge plus Farbpaar fuer gerade und ungerade Punkte.
; Laeufe vor dem Ausschnitt werden uebersprungen, mit Sprungmarken
; bei x 208 und 416, damit nicht jede Zeile von vorn gelesen wird.
; Lange Laeufe haben eine eigene Kennung (D0h). Das genaue Format
; erzeugt tools/make_art.py; hier wird es nur gelesen.
put_bg:
 push ds
 mov ds,[cs:bgseg]
 mov ax,[cs:reg_x]
 add ax,[cs:cw]
 mov [cs:reg_x1],ax
 mov di,O_COMP
 mov bp,[cs:chh]
 mov si,[cs:reg_y]
 shl si,1
 mov [cs:rowp],si
.row:
 mov si,[cs:rowp]
 add word [cs:rowp],2
 mov si,[si]
 xor ax,ax
 xor dx,dx
 mov al,[si]
 mov dl,[si+1]
 add si,2
 xor bx,bx
 cmp word [cs:reg_x],208
 jb .go
 add si,ax
 mov bx,208
 cmp word [cs:reg_x],416
 jb .go
 add si,dx
 mov bx,416
.go:
 mov dx,[cs:reg_x]               ; DX = naechstes x, BX = Ende des Laufs
.skip:
 call .run
 add bx,cx
 cmp bx,dx
 jbe .skip
.draw:
 mov cx,bx
 cmp cx,[cs:reg_x1]
 jbe .c
 mov cx,[cs:reg_x1]
.c:
 sub cx,dx
 mov ah,al
 and ah,15                       ; Farbe fuer ungerade x
 SHR4 al                         ; ... fuer gerade
 test dl,1
 jz .even
 xchg al,ah
.even:
 add dx,cx
 shr cx,1
 rep stosw
 jnc .ok
 stosb
.ok:
 cmp dx,[cs:reg_x1]
 jae .end
 call .run
 add bx,cx
 jmp .draw
.end:
 dec bp
 jnz .row
 pop ds
 ret
.run:                               ; naechster Lauf -> CX = Laenge, AL = Farbpaar
 mov al,[si]
 inc si
 mov cx,ax
 and cx,15
 inc cx
 and al,0xf0
 cmp al,0xd0
 je .long
 mov ah,al
 SHR4 ah
 or al,ah
 ret
.long:
 mov cl,[si]
 mov al,[si+1]
 inc si
 inc si
 ret

; Figur BX in O_COMP, auf den Ausschnitt zugeschnitten. ES = Speicherblock
; Figur in den Ausschnitt malen: Bildlaeufe je Zeile, durchsichtige
; Laeufe auslassen, Farben ueber die Farbtabelle der Figur umsetzen
; und bei Spiegelung die Laeufe von rechts nach links setzen.
; Zeilen und Laufteile ausserhalb des Ausschnitts werden abgeschnitten,
; statt ueber den Teilbild-Speicher hinauszuschreiben.
put_slot:
 call slot_rect
 jc .no
 sub ax,[cs:reg_x]
 cmp ax,[cs:cw]
 jge .no
 mov di,ax
 add di,cx
 jle .no
 sub dx,[cs:reg_y]
 cmp dx,[cs:chh]
 jge .no
 mov di,dx
 add di,si
 jg .do
.no:
 ret
.do:
 mov [cs:sx],ax
 mov [cs:sy],dx
 mov [cs:swid],cx
 mov [cs:srows],si
 push bx
 mov al,[cs:bx+A_MIR]
 mov [cs:mirror],al
 mov ax,[cs:bx+A_MAP]
 mov [cs:rmap],ax
 mov al,[cs:bx+A_SPR]
 xor ah,ah
 mov si,ax
 shl si,1
 mov si,[cs:sprtab+si]
 add si,2
.row:
 mov dx,[cs:sy]
 cmp dx,[cs:chh]
 jge .done
 xor cx,cx
 mov cl,[cs:si]
 inc si
 or dx,dx
 jns .draw
 add si,cx                       ; Zeile liegt darueber
 jmp .nextrow
.draw:
 jcxz .nextrow
 mov [cs:runs],cx
 mov ax,dx
 mul word [cs:cw]
 mov [cs:rowbase],ax
 xor bp,bp                       ; BP = Stelle in der Bildzeile
.run:
 mov al,[cs:si]
 inc si
 mov cl,al
 and cx,15
 inc cx
 mov di,bp
 add bp,cx
 xor bx,bx
 mov bl,al
 SHR4 bl
 cmp bl,TRANSP
 je .nx
 add bx,[cs:rmap]
 mov al,[cs:bx]
 cmp byte [cs:mirror],0
 je .f
 mov di,[cs:swid]
 sub di,bp
.f:
 add di,[cs:sx]
 mov dx,di
 add dx,cx
 or di,di
 jns .a
 xor di,di
.a:
 cmp dx,[cs:cw]
 jle .b
 mov dx,[cs:cw]
.b:
 mov cx,dx
 sub cx,di
 jle .nx
 add di,[cs:rowbase]
 rep stosb
.nx:
 dec word [cs:runs]
 jnz .run
.nextrow:
 inc word [cs:sy]
 dec word [cs:srows]
 jnz .row
.done:
 pop bx
 ret

; O_COMP -> 4-Bit-Bitmap bei O_BMP, ein- oder zweifach
pack:
 push ds
 push bp
 push es
 pop ds
 mov di,O_BMP
 mov ax,[cs:cw]
 mul word [cs:scale]
 stosw
 mov ax,[cs:chh]
 mul word [cs:scale]
 stosw
 mov ax,0x0100                   ; unkomprimiert, BMF_4BIT
 stosw
 mov si,O_COMP
 mov dx,[cs:chh]
 mov cl,4
 cmp word [cs:scale],1
 jne .double
.row:
 mov bp,[cs:cw]
 shr bp,1
.px:
 lodsw
 shl al,cl
 or al,ah
 stosb
 dec bp
 jnz .px
 dec dx
 jnz .row
 jmp .r
.double:
 push di
 mov bp,[cs:cw]
.dpx:
 lodsb
 mov ah,al
 shl al,cl
 or al,ah
 stosb
 dec bp
 jnz .dpx
 pop bx
 push si
 mov si,bx
 mov cx,[cs:cw]
 rep movsb
 pop si
 mov cl,4
 dec dx
 jnz .double
.r:
 pop bp
 pop ds
 ret

; Bild AL einzeln auf Farbe AH bei CX, DX (Spielfeld, auch Leiste und Tafel)
icon:
 mov bx,tmpslot
 mov [cs:bx+A_SPR],al
 mov byte [cs:bx+A_MIR],0
 mov word [cs:bx+A_MAP],identity
 mov [cs:reg_x],cx
 mov [cs:reg_y],dx
 mov al,ah
 push ax
 SHL4 cx
 SHL4 dx
 mov [cs:bx+A_X],cx
 mov [cs:bx+A_Y],dx
 call slot_rect
 mov [cs:cw],cx
 mov [cs:chh],si
 mov ax,cx
 mul si
 mov cx,ax
 pop ax
 push es
 mov es,[cs:gseg]
 cld
 xor di,di
 rep stosb
 call put_slot
 call pack
 pop es
 jmp blit

; Kleine GEOS-Hilfen: Farbe setzen, Rechteck fuellen, Kasten in
; Landschaftskoordinaten, Berkeley 12 (doppelt 24) und Text aus dem
; Puffer buf. DI (GState) bleibt erhalten, weil die Aufrufer ihn
; weiterbenutzen. center_at misst die Textbreite mit den Berkeley-
; Breiten bw12, statt den Kernel zu fragen; bei doppelter Groesse
; wird die Breite verdoppelt. buf_* baut Texte aus Stuecken und
; Zahlen zusammen, bevor sie gezeichnet werden.
; ---- GEOS-Aufrufe, die DI (GState) erhalten
set_area:
 push di
 xor ah,ah
 KCALL 355                       ; GrSetAreaColor
 pop di
 ret
set_text_color:
 mov di,[cs:gstate]
 push di
 xor ah,ah
 KCALL 359                       ; GrSetTextColor
 pop di
 ret
fill_rect:
 push di
 KCALL 336                       ; GrFillRect
 pop di
 ret

; Rechteck in Farbe [col], Spielfeld-Koordinaten AX, BX, CX, DX
box:
 push cx
 push dx
 push ax
 push bx
 mov al,[cs:col]
 mov di,[cs:gstate]
 call set_area
 pop bx
 pop ax
 call to_screen
 mov si,ax
 mov dx,bx
 pop bx
 pop ax
 push dx
 call to_screen
 mov cx,ax
 mov ax,si
 mov dx,bx
 pop bx
 jmp fill_rect

; Berkeley 12 (doppelt: 24)
font12:
 mov ax,12
 mul word [cs:scale]
 mov dx,ax
 xor ah,ah
 mov cx,FONT_UI
 mov di,[cs:gstate]
 push di
 KCALL 366                       ; GrSetFont
 pop di
 push di
 xor al,al
 mov ah,0xff
 KCALL 362                       ; GrSetTextStyle
 pop di
 ret

; buf bei AX, BX (Spielfeld)
text:
 call to_screen
text_abs:
 mov cx,[cs:blen]
 jcxz .r
 mov si,buf
 mov di,[cs:gstate]
 push ds
 push cs
 pop ds
 KCALL 330                       ; GrDrawText
 pop ds
.r:
 ret

; buf in der Mitte der Tafel, BX = y in der Tafel
center:
 add bx,PY0
 mov ax,(PX0+PX1)/2
; ... oder um AX herum, BX = y im Spielfeld
center_at:
 call to_screen
 push ax
 push bx
 xor dx,dx
 xor si,si
.w:
 cmp si,[cs:blen]
 jae .e
 mov bl,[cs:buf+si]
 xor bh,bh
 sub bx,0x20
 mov al,[cs:bw12+bx]
 xor ah,ah
 add dx,ax
 inc si
 jmp .w
.e:
 mov ax,dx
 mul word [cs:scale]
 shr ax,1
 mov cx,ax
 pop bx
 pop ax
 sub ax,cx
 jmp text_abs

; ---- Textpuffer
buf_reset:
 mov word [cs:blen],0
 ret
; SI = Text mit 0 am Ende: anhaengen
buf_z:
 mov al,[cs:si]
 or al,al
 jz .r
 inc si
 mov bx,[cs:blen]
 mov [cs:buf+bx],al
 inc word [cs:blen]
 jmp buf_z
.r:
 ret
buf_num:
 xor cx,cx
 mov bx,10
.div:
 xor dx,dx
 div bx
 push dx
 inc cx
 or ax,ax
 jnz .div
.out:
 pop ax
 add al,'0'
 mov bx,[cs:blen]
 mov [cs:buf+bx],al
 inc word [cs:blen]
 loop .out
 ret
buf_new:                          ; leeren und Text SI hinein
 call buf_reset
 jmp buf_z

; Leiste unter der Landschaft: huddirty sagt, welche Teile neu zu
; zeichnen sind (Punkte, Schuss, Kugeln, Meldung, alles). Hinter
; der Pausetafel gilt der alte Zustand, damit die Leiste nicht
; auf Pause umspringt. Beim Zielen zeigt die Leiste den kommenden
; Schuss und die noch erreichbaren Sterne, im Flug die noch abzu-
; feuernden Kugeln. Rechts steht die Meldung oder der Levelname,
; auf der Karte die gesammelten Sterne von allen. Jeder Teil loescht
; erst seinen Streifen, damit keine alten Ziffern stehen bleiben.
; Die Koordinaten sind von Hand gesetztes Layout ohne weitere
; Belegung; sie haengen an SW, SH und HUDH.
; ---------------------------------------------------------------- Leiste
; huddirty: 1 Punkte, 2 Schuesse, 4 Kugeln, 8 Mitteilung, 0x80 alles
%define HB 1                      ; dunkelblau
%macro BOX 5
 mov byte [cs:col],%5
 mov ax,%1
 mov bx,%2
 mov cx,%3
 mov dx,%4
 call box
%endmacro
%macro TXT 3                      ; x, y, Text
 mov si,%3
 call buf_new
 mov ax,%1
 mov bx,%2
 call text
%endmacro

paint_hud:
 mov al,[cs:mode]                ; hinter der Pausetafel gilt der alte Zustand
 cmp al,M_PAUSE
 jne .m
 mov al,[cs:oldmode]
.m:
 cmp al,[cs:hudmode]
 je .same
 mov [cs:hudmode],al
 or byte [cs:huddirty],6
.same:
 cmp byte [cs:huddirty],0
 jne .do
 ret
.do:
 call font12
 test byte [cs:huddirty],0x80
 jz .parts
 BOX 0,SH,SW,SH+HUDH,HB
 BOX 0,SH,SW,SH+3,6
 BOX 0,SH,SW,SH+1,14
 BOX 0,SH+3,SW,SH+4,0
 cmp byte [cs:mode],M_TITLE
 je .parts
 mov al,14
 call set_text_color
 TXT 92,SH+12,t_points
.parts:
 cmp byte [cs:mode],M_TITLE
 jne .game
 jmp .msg
.game:
 test byte [cs:huddirty],0x80
 jz .p1
 mov al,14
 call set_text_color
 mov si,t_level
 call buf_new
 mov ax,[cs:level]
 inc ax
 call buf_num
 mov ax,12
 mov bx,SH+12
 call text
.p1:
 test byte [cs:huddirty],1
 jz .p2
 BOX 152,SH+10,205,SH+30,HB
 mov al,15
 call set_text_color
 call buf_reset
 mov ax,[cs:score]
 call buf_num
 mov ax,154
 mov bx,SH+12
 call text
.p2:
 test byte [cs:huddirty],2
 jz .p4
 BOX 206,SH+8,344,SH+32,HB
 mov al,14
 call set_text_color
 mov si,t_shot
 call buf_new
 mov ax,[cs:turn]
 cmp byte [cs:hudmode],M_AIM     ; beim Zielen: der kommende Schuss
 je .nx
 cmp byte [cs:hudmode],M_MOVE
 je .nx
 or ax,ax
 jz .nx
 dec ax
.nx:
 inc ax
 push ax
 call buf_num
 mov ax,208
 mov bx,SH+12
 call text
 pop ax
 mov cx,3                        ; so viele Sterne sind noch drin
 cmp ax,[cs:par3]
 jbe .st
 dec cx
 cmp ax,[cs:par2]
 jbe .st
 dec cx
.st:
 mov dx,cx
 mov cx,284
 mov bx,SH+10
 mov ah,HB
 call star_row
.p4:
 test byte [cs:huddirty],4
 jz .msg
 BOX 352,SH+8,412,SH+32,HB
 mov al,SP_BALL0
 mov ah,HB
 mov cx,354
 mov dx,SH+15
 call icon
 mov al,15
 call set_text_color
 mov si,t_times
 call buf_new
 mov ax,[cs:nballs]
 cmp byte [cs:hudmode],M_FLY
 jne .nb
 mov ax,[cs:tofire]
.nb:
 call buf_num
 mov ax,368
 mov bx,SH+12
 call text
.msg:
 test byte [cs:huddirty],8
 jz .r
 BOX 416,SH+8,SW,SH+32,HB
 mov al,11
 call set_text_color
 cmp word [cs:msgt],0
 je .name
 mov si,[cs:msgptr]
 call buf_new
 jmp .show
.name:                              ; sonst steht hier der Name des Levels
 cmp byte [cs:mode],M_TITLE
 je .total
 mov si,[cs:lname]
 call buf_new
.show:
 mov ax,420
 mov bx,SH+12
 call text
.r:
 mov byte [cs:huddirty],0
 ret
.total:                             ; Karte: gesammelte Sterne
 mov si,t_total
 call buf_new
 xor bx,bx
 xor ax,ax
 xor dx,dx
.sum:
 mov dl,[cs:stars+bx]
 add ax,dx
 inc bx
 cmp bx,NLEV
 jb .sum
 call buf_num
 mov si,t_of
 call buf_z
 mov ax,NLEV*3
 call buf_num
 jmp .show

; drei Sterne ab CX, BX auf Farbe AH, DX davon leuchten
star_row:
 mov si,3
.l:
 push si
 push dx
 push cx
 push bx
 push ax
 mov al,SP_STAR0
 or dx,dx
 jle .off
 inc al
.off:
 mov dx,bx
 call icon
 pop ax
 pop bx
 pop cx
 pop dx
 pop si
 dec dx
 add cx,19
 dec si
 jnz .l
 ret

; Holztafel: Rahmen, Bretter, Naegel, dann je nach Zustand Pause,
; Levelkarte, Sieg oder Niederlage. Die Karte zeigt 10 mal 4
; Felder: grau verschlossen mit Schloss, offen mit Nummer,
; geschafft in Gruen mit kleinen Sternen; der weisse Rahmen zeigt
; das naechste Level. map_hit rechnet einen Klick in das Level um
; und meldet Klicks in die Zwischenraeume als daneben.
; Sieg zeigt Lob, Sterne, Schuesse und Punkte und die Grenze fuer
; drei Sterne; nach dem letzten Level den Befreiungssatz statt
; Naechstes Level. Niederlage zeigt Ergebnis und Versuch es noch
; einmal. LINE12 ist die Kurzform fuer eine zentrierte Zeile.
; ---------------------------------------------------------------- Tafel
%macro LINE12 3                   ; y, Farbe, Text
 mov al,%2
 call set_text_color
 mov si,%3
 call buf_new
 mov bx,%1
 call center
%endmacro
%define PB 6                      ; Holz

paint_panel:
 ; Holztafel mit Eisenbeschlag
 BOX PX0,PY0,PX1,PY1,0
 BOX PX0+1,PY0+1,PX1-1,PY1-1,8
 BOX PX0+1,PY0+1,PX1-1,PY0+2,15
 BOX PX0+1,PY0+1,PX0+2,PY1-1,15
 BOX PX0+5,PY0+5,PX1-5,PY1-5,0
 BOX PX0+6,PY0+6,PX1-6,PY1-6,PB
 BOX PX0+6,PY0+6,PX1-6,PY0+7,14
 BOX PX0+6,PY0+6,PX0+7,PY1-6,14
 mov cx,4                         ; Bretterfugen
.b:
 push cx
 mov ax,41
 mul cx
 mov bx,ax
 add bx,PY0+6
 mov dx,bx
 inc dx
 mov ax,PX0+7
 mov cx,PX1-6
 mov byte [cs:col],0
 call box
 pop cx
 loop .b
 mov si,nails
.nail:
 mov ax,[cs:si]
 or ax,ax
 jz .nd
 mov bx,[cs:si+2]
 push si
 mov cx,ax
 mov dx,bx
 add cx,4
 add dx,4
 mov byte [cs:col],15
 push ax
 push bx
 call box
 pop bx
 pop ax
 inc ax
 inc bx
 mov cx,ax
 mov dx,bx
 add cx,3
 add dx,3
 mov byte [cs:col],8
 call box
 pop si
 add si,4
 jmp .nail
.nd:
 call font12
 mov al,[cs:mode]
 cmp al,M_PAUSE
 jne .n
 mov al,SP_DUB
 mov dx,PY0+40
 call panel_dragon
 LINE12 108,14,t_pause
 LINE12 134,15,t_pause2
 ret
.n:
 cmp al,M_WIN
 je panel_win
 cmp al,M_LOST
 je panel_lost

; Levelkarte: 10 x 4 Felder
%define MX0 PX0+20
%define MY0 PY0+52
panel_map:
 LINE12 12,15,t_a1
 LINE12 28,15,t_a2
 xor si,si
.l:
 push si
 mov ax,si
 mov cl,10
 div cl                          ; AL = Zeile, AH = Spalte
 push ax
 mov al,ah
 mov cl,28
 mul cl
 add ax,MX0
 mov [cs:mpx],ax
 pop ax
 mov cl,31
 mul cl
 add ax,MY0
 mov [cs:mpy],ax
 mov ax,si
 call unlocked
 mov al,8                        ; verschlossen
 jc .c
 mov al,11                       ; offen
 cmp byte [cs:stars+si],0
 je .c
 mov al,2                        ; geschafft
.c:
 mov [cs:mcol],al
 mov ax,[cs:mpx]
 mov bx,[cs:mpy]
 mov cx,ax
 mov dx,bx
 add cx,26
 add dx,28
 mov byte [cs:col],0
 cmp si,[cs:level]
 jne .fr
 mov byte [cs:col],15            ; hier geht es weiter
.fr:
 call box
 mov ax,[cs:mpx]
 mov bx,[cs:mpy]
 mov cx,ax
 mov dx,bx
 inc ax
 inc bx
 add cx,25
 add dx,27
 mov byte [cs:col],15
 call box
 mov ax,[cs:mpx]
 mov bx,[cs:mpy]
 mov cx,ax
 mov dx,bx
 inc ax
 inc ax
 inc bx
 inc bx
 add cx,25
 add dx,27
 push ax
 mov al,[cs:mcol]
 mov [cs:col],al
 pop ax
 call box
 pop si
 push si
 cmp byte [cs:mcol],8
 jne .num
 mov al,SP_LOCK
 mov ah,8
 mov cx,[cs:mpx]
 mov dx,[cs:mpy]
 add cx,5
 add dx,5
 call icon
 jmp .next
.num:
 xor ax,ax
 cmp byte [cs:mcol],2
 jne .black
 mov al,15
.black:
 call set_text_color
 call buf_reset
 pop si
 push si
 mov ax,si
 inc ax
 call buf_num
 mov ax,[cs:mpx]
 add ax,13
 mov bx,[cs:mpy]
 add bx,3
 call center_at
 pop si
 push si
 mov dl,[cs:stars+si]            ; kleine Sterne
 xor dh,dh
 or dx,dx
 jz .next
 mov cx,[cs:mpx]
 inc cx
.s:
 push cx
 push dx
 mov al,SP_MST1
 mov dx,[cs:mpy]
 add dx,20
 mov ah,[cs:mcol]
 inc cx
 call icon
 pop dx
 pop cx
 add cx,8
 dec dx
 jnz .s
.next:
 pop si
 inc si
 cmp si,NLEV
 jae .done
 jmp .l
.done:
 LINE12 182,14,t_a3
 ret

; AX, BX = Klick -> AX = Level, CF = 1: daneben
map_hit:
 sub ax,MX0
 js .no
 sub bx,MY0
 js .no
 mov cl,28
 div cl
 cmp ah,26
 jae .no
 cmp al,10
 jae .no
 mov dl,al
 mov ax,bx
 mov cl,31
 div cl
 cmp ah,28
 jae .no
 cmp al,4
 jae .no
 mov cl,10
 mul cl
 xor dh,dh
 add ax,dx
 clc
 ret
.no:
 stc
 ret

; Funki AL in der Mitte der Tafel, y = DX
panel_dragon:
 mov ah,PB
 mov cx,(PX0+PX1)/2-32
 jmp icon

panel_win:
 mov al,SP_DH0
 mov dx,PY0+12
 call panel_dragon
 mov si,t_win3
 mov al,[cs:nstars]
 cmp al,3
 je .t
 mov si,t_win2
 cmp al,2
 je .t
 mov si,t_win1
.t:
 push si
 mov al,14
 call set_text_color
 pop si
 call buf_new
 mov bx,74
 call center
 xor dx,dx
 mov dl,[cs:nstars]
 mov cx,(PX0+PX1)/2-28
 mov bx,PY0+96
 mov ah,PB
 call star_row
 call result
 mov si,t_next
 mov ax,[cs:level]
 inc ax
 cmp ax,NLEV
 jb .n
 LINE12 172,11,t_all
 mov si,t_a3
.n:
 push si
 mov al,14
 call set_text_color
 pop si
 call buf_new
 mov bx,188
 jmp center

; "Schuesse: 4   Punkte: 1230", darunter wie viele es fuer drei Sterne sein duerfen
result:
 mov al,15
 call set_text_color
 mov si,t_shots
 call buf_new
 mov ax,[cs:turn]
 call buf_num
 mov si,t_gap
 call buf_z
 mov si,t_points
 call buf_z
 mov si,t_sp
 call buf_z
 mov ax,[cs:score]
 call buf_num
 mov bx,134
 call center
 mov si,t_par
 call buf_new
 mov ax,[cs:par3]
 call buf_num
 mov si,t_par2
 call buf_z
 mov bx,150
 jmp center

panel_lost:
 mov al,SP_DS
 mov dx,PY0+24
 call panel_dragon
 LINE12 92,14,t_lost
 LINE12 108,15,t_lost2
 call result
 LINE12 188,14,t_again
 ret

; Spielstand in STATE: Kennung KD, Ton, Ziellinie und Sterne je
; Level. Geladen wird nur bei richtiger Kennung; die Werte werden
; auf ihre gueltigen Bits begrenzt, damit eine fremde oder kaputte
; Datei keine ungueltigen Zustaende erzeugt. Gespeichert wird bei
; Sieg, Ton- und Ziellinien-Wechsel und nach dem Loeschen.
; Fehler beim Oeffnen oder Schreiben werden still uebergangen:
; Das Spiel laeuft auch ohne Spielstand weiter.
; ---------------------------------------------------------------- Datei
; STATE\KUGELDR.SAV: 'KD', Ton, Ziellinie, Sterne je Level
%define SAVELEN 4+NLEV
goto_state:
 mov ax,0
 KCALL 76
 mov bx,0
 mov dx,statedir
 KCALL 51                        ; FileSetCurrentPath
 ret

load_game:
 push ds
 push cs
 pop ds
 mov word [savebuf],0
 call goto_state
 mov al,0xc0
 mov dx,savename
 KCALL 52                        ; FileOpen
 jc .out
 push ax
 mov bx,ax
 mov al,0
 mov cx,SAVELEN
 mov dx,savebuf
 KCALL 58                        ; FileRead
 pop bx
 mov ax,0
 KCALL 54                        ; FileClose
 cmp word [savebuf],'KD'
 jne .out
 mov al,[savebuf+2]
 and al,1
 mov [soundon],al
 mov al,[savebuf+3]
 and al,1
 mov [dotson],al
 xor bx,bx
.b:
 mov al,[savebuf+4+bx]
 and al,3
 mov [stars+bx],al
 inc bx
 cmp bx,NLEV
 jb .b
.out:
 pop ds
 ret

save_game:
 push ds
 push cs
 pop ds
 call goto_state
 mov word [savebuf],'KD'
 mov al,[soundon]
 mov [savebuf+2],al
 mov al,[dotson]
 mov [savebuf+3],al
 xor bx,bx
.b:
 mov al,[stars+bx]
 mov [savebuf+4+bx],al
 inc bx
 cmp bx,NLEV
 jb .b
 mov ah,1
 mov al,0xc1
 mov cx,0
 mov dx,savename
 KCALL 53                        ; FileCreate
 jc .out
 push ax
 mov bx,ax
 mov cx,SAVELEN
 mov ax,0
 mov dx,savebuf
 KCALL 59                        ; FileWrite
 pop bx
 mov ax,0
 KCALL 54                        ; FileClose
.out:
 pop ds
 ret

; Daten: Texte je Sprache (die englische Fassung hat eine eigene
; Spielstand-Datei, damit sich die Fassungen nicht vermischen),
; Nagelpositionen der Tafel, Behandler-Tabelle in der Reihenfolge
; der T_*-Arten, Schraege-Richtungen, Huepf- und Funkeltabellen
; und die Farbtabellen der Steine. maps/identity setzen die Farben
; eines Steinbildes auf die jeweilige Steinfarbe um; mapflash ist
; das Blink-Weiss, digblack/digwhite machen Zahlen einfarbig.
; statics setzt die festen Figuren, TON die Toene als Teiler des
; Zeitgebers plus Dauer; pitch ist die steigende Tonleiter der
; Trefferserie. Danach die erzeugten Bild- und Leveldaten und die
; Berkeley-Breiten; sie werden hier nur eingebunden.
; ---------------------------------------------------------------- Daten
statedir: db 'STATE',0
%ifdef LANG_EN
savename:  db 'KUGELDEN.SAV',0
t_level:   db 'Level ',0
t_points:  db 'Score:',0
t_shot:    db 'Shot ',0
t_shots:   db 'Shots: ',0
t_son:     db 'Sound on',0
t_soff:    db 'Sound off',0
t_locked:  db 'Still walled up!',0
t_danger:  db 'Watch out: wall is near!',0
t_sure:    db 'Choose again to erase',0
t_cleared: db 'Progress erased',0
t_pause:   db 'Pause',0
t_pause2:  db 'Click or P: go on',0
t_a1:      db 'Aim with the mouse, a click spits fire.',0
t_a2:      db 'Break all bricks before they land!',0
t_a3:      db 'Click a level',0
t_total:   db 'Stars: ',0
t_of:      db ' of ',0
t_win3:    db 'Fantastic!',0
t_win2:    db 'Very good!',0
t_win1:    db 'Well done!',0
t_par:     db 'Three stars: up to ',0
t_par2:    db ' shots',0
t_next:    db 'Click: next level',0
t_all:     db 'The castle is free again!',0
t_lost:    db 'The wall has come down!',0
t_lost2:   db 'Funki takes a deep breath ',0xC9,0
t_again:   db 'Click: try again',0
%else
savename:  db 'KUGELDR.SAV',0
t_level:   db 'Level ',0
t_points:  db 'Punkte:',0
t_shot:    db 'Schuss ',0
t_shots:   db 'Sch',0x9F,'sse: ',0
t_son:     db 'Ton an',0
t_soff:    db 'Ton aus',0
t_locked:  db 'Noch zugemauert!',0
t_danger:  db 'Achtung, die Mauer naht!',0
t_sure:    db 'Nochmal: alles l',0x9A,'schen',0
t_cleared: db 'Spielstand gel',0x9A,'scht',0
t_pause:   db 'Pause',0
t_pause2:  db 'Klick oder P: weiter',0
t_a1:      db 'Mit der Maus zielen, Klick spuckt Feuer.',0
t_a2:      db 'Zerlege alle Steine, ehe sie unten sind!',0
t_a3:      db 'Klick auf ein Level',0
t_total:   db 'Sterne: ',0
t_of:      db ' von ',0
t_win3:    db 'Fabelhaft!',0
t_win2:    db 'Sehr gut!',0
t_win1:    db 'Geschafft!',0
t_par:     db 'Drei Sterne: h',0x9A,'chstens ',0
t_par2:    db ' Sch',0x9F,'sse',0
t_next:    db 'Klick: n',0x8A,'chstes Level',0
t_all:     db 'Die Burg ist wieder frei!',0
t_lost:    db 'Die Mauer ist unten!',0
t_lost2:   db 'Funki holt tief Luft ',0xC9,0
t_again:   db 'Klick: noch einmal',0
%endif
t_times:   db 'x ',0
t_sp:      db ' ',0
t_gap:     db '    ',0
nails: dw PX0+9,PY0+9, PX1-13,PY0+9, PX0+9,PY1-13, PX1-13,PY1-13, 0

handlers:
 dw h_stat,h_twk,h_cat,h_ghost,h_torch,h_bat,h_drag,h_eff,h_label,h_stat
; Aussennormale der Schraege je Feldart (mal 3 und 4 durch 5)
trisx:    db 0,0,1,-1,1,-1
trisy:    db 0,0,-1,-1,1,1
bobtab:   db 0,18,34,44,48,44,34,18,0,-18,-34,-44,-48,-44,-34,-18
twktab:   db SP_TWK0,SP_TWK1,SP_TWK2,SP_TWK1,SP_TWK0
; Farbtabellen der Steine: 9 = Flaeche, 11 = Licht, 1 = Schatten
maps:     db 0,8,2,3,4,5,6,7,8,7,10,15,12,13,14,15      ; weiss (Kalkstein)
          db 0,6,2,3,4,5,6,7,8,14,10,15,12,13,14,15     ; gelb
          db 0,2,2,3,4,5,6,7,8,10,10,15,12,13,14,15     ; gruen
          db 0,3,2,3,4,5,6,7,8,11,10,15,12,13,14,15     ; tuerkis
identity: db 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15      ; blau
          db 0,4,2,3,4,5,6,7,8,12,10,14,12,13,14,15     ; rot
mapflash: db 0,7,2,3,4,5,6,7,8,15,10,15,12,13,14,15
digblack: times 16 db 0
digwhite: times 16 db 15
; feste Figuren: Platz, Art, Bild, P; x, y
%macro ST 6
 db %1,%2,%3,%4
 dw %5,%6
%endmacro
statics:
 ST 0,T_TWK,NOSPR,0,  150,34
 ST 1,T_TWK,NOSPR,9,  306,60
 ST 2,T_TWK,NOSPR,17, 402,120
 ST 3,T_TWK,NOSPR,25, 196,160
 ST S_CAT,  T_CAT,SP_CAT0,0, 39,58
 ST S_GHOST,T_GHOST,SP_GH0,0, 551,98
 ST 6,T_TORCH,SP_TOR0,0, 78,146
 ST 7,T_TORCH,SP_TOR0,1, 522,146
 ST S_BAT,  T_BAT,NOSPR,200, FX0,40
 ST S_DRAG, T_DRAG,SP_DU0,0, 280,DRAGY
 ST S_LOGO,  T_STAT,SP_LOGO0,0, 152,18
 ST S_LOGO+1,T_STAT,SP_LOGO1,0, 312,18
 db NOSPR

; Toene: Teiler 1193182/f, Schritte zu 1/36 s
%macro TON 2
 dw 1193182/%1
 db %2
%endmacro
snd_tick: TON 1400,1
 dw 0
snd_spit: TON 240,1
 dw 0
snd_bolt: TON 2600,1
 TON 1900,1
 TON 2300,1
 dw 0
snd_flam: TON 1047,2
 TON 1568,3
 dw 0
snd_boom: TON 160,2
 TON 110,2
 TON 80,2
 TON 60,3
 dw 0
snd_nope: TON 220,3
 TON 165,5
 dw 0
snd_sink: TON 130,2
 TON 98,3
 dw 0
snd_start: TON 523,3
 TON 659,3
 TON 784,3
 TON 1047,6
 dw 0
snd_win: TON 784,4
 TON 784,2
 TON 1047,4
 TON 988,2
 TON 1047,2
 TON 1319,5
 TON 1175,2
 TON 1319,2
 TON 1568,12
 dw 0
snd_lost: TON 659,5
 TON 622,5
 TON 587,5
 TON 440,14
 dw 0
; Tonleiter der Serie (Pentatonik)
pitch: dw 0
%assign i 0
%rep 20
 %assign o i/5
 %assign n i % 5
 %if n=0
  %assign f 392
 %elif n=1
  %assign f 440
 %elif n=2
  %assign f 523
 %elif n=3
  %assign f 587
 %else
  %assign f 659
 %endif
 %rep o
  %assign f f*2
 %endrep
 dw 1193182/f
 %assign i i+1
%endrep

%include "art.inc"
%include "levels.inc"
%include "berkwidth.inc"
%include "logo.inc"

; Variablen: Alle veraenderlichen Werte stehen hier am Ende und
; werden nicht als Teil des Programms gespeichert; inited sagt, ob
; init_game schon lief. Die Byte-Schalter steuern Zeichnen und
; Ablauf (full, fielddirty, huddirty, aimdirty), die VAR-Worte sind
; Zaehler, Spielwerte, Physik-Zwischenwerte, Zeichenrechtecke und
; Puffer. stars und savebuf gehoeren zum Spielstand, buf ist der
; Textpuffer, tmpslot die Hilfsfigur zum Malen einzelner Bilder,
; pball die Geisterkugel der Ziellinie und kq die Zerfalls-Schlange.
; Die Feldtabellen ctype bis cdirty haben je ein Byte pro Feld;
; balls und slots sind die Satz-Tabellen der Kugeln und Figuren.
; ---------------------------------------------------------------- Variablen
var_start:
inited:   db 0
snd_kill: TON 523,2                 ; Ton der Serie, die Hoehe setzt kill
          dw 0
laid:     db 0
running:  db 0                    ; der Tick laeuft
mode:     db M_TITLE
oldmode:  db 0
panelon:  db 1
full:     db 0                    ; alles neu zeichnen
fielddirty: db 0                  ; die Mauer sinkt
soundon:  db 1
dotson:   db 1
beeping:  db 0
sndt:     db 0
huddirty: db 0
hudmode:  db 0
mson:     db 0                    ; zuletzt mit der Maus gezielt
mirror:   db 0
col:      db 0
mcol:     db 0
aimdirty: db 0
ghost:    db 0                    ; ball_sub rechnet nur die Ziellinie
hres:     db 0
ktype:    db 0
lost:     db 0
danger:   db 0
fast:     db 0
nstars:   db 0
pfx:      db 0
numn:     db 0
numbuf:   db 0,0,0
%macro VAR 1-*
 %rep %0
%1: dw 0
 %rotate 1
 %endrep
%endmacro
 VAR sndptr,steps,credit,clk,biost,overt,suret,wint
 VAR level,rows,ncell,shift,left,nballs,par3,par2,lname
 VAR score,turn,combo,extra,tofire,firet,flying,ft,subs
 VAR lx,newx,aim,vx0,vy0,yoff
 VAR hnx,hny,hc0,hc1,hr,hr1,hc,hsx,hsy,tsx,tsy,tcx,tcy
 VAR kqh,kqn,kr,kc,ka
 VAR msx,msy,msgptr,msgt,tgx,tgy,mpx,mpy
 VAR gseg,bgseg,gstate,sv_ods,sv_osi,vw,vh,ox0,oy0
 VAR tl0,tl1,tl2,reg_x,reg_y,reg_x1,cw,chh,rowp
 VAR sx,sy,swid,srows,runs,rowbase
 VAR pc0,pc1,pr,px,py,dxm,dyo,dmap,blen
seed:     dw 1
scale:    dw 1
rmap:     dw identity
stars:    times NLEV db 0
savebuf:  times SAVELEN db 0
buf:      times 80 db 0
tmpslot:  times A_MAP db 0
          dw identity,2000
          times ASIZE-A_MAP-4 db 0
pball:    times BSIZE db 0
kq:       times NC dw 0           ; Schlange der zerfallenden Felder
ctype:    times NC db 0
chp:      times NC db 0
cmax:     times NC db 0
ccol:     times NC db 0
cfx:      times NC db 0
cused:    times NC db 0
cdirty:   times NC db 0
balls:    times MAXB*BSIZE db 0
slots:    times NS*ASIZE db 0
var_end:
G1_FINISH
