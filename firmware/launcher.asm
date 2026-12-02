	ROMW 16
intybasic_map:	equ 0	; ROM map used
intybasic_jlp:	equ 0	; JLP is used
intybasic_cc3:	equ 0	; CC3 is used and where is RAM
intybasic_ecs:	equ 0	; Forces to include ECS startup
intybasic_voice:	equ 0	; Forces to include voice library
intybasic_flash:	equ 0	; Forces to include Flash memory library
intybasic_scroll:	equ 0	; Forces to include scroll library
intybasic_col:	equ 0	; Forces to include collision detection
intybasic_keypad:	equ 0	; Forces to include keypad library
intybasic_music:	equ 0	; Forces to include music library
intybasic_music_ecs:	equ 0	; Forces to include music library
intybasic_music_volume:	equ 0	; Forces to include music volume change
intybasic_stack:	equ 0	; Forces to include stack overflow checking
intybasic_numbers:	equ 1	; Forces to include numbers library
intybasic_fastmult:	equ 0	; Forces to include fast multiplication
intybasic_fastdiv:	equ 0	; Forces to include fast division/remainder
	;
	; Prologue for IntyBASIC programs
	; by Oscar Toledo G.  http://nanochess.org/
	;
	; Revision: Jan/30/2014. Spacing adjustment and more comments.
	; Revision: Apr/01/2014. It now sets the starting screen pos. for PRINT
	; Revision: Aug/26/2014. Added PAL detection code.
	; Revision: Dec/12/2014. Added optimized constant multiplication routines.
	;                        by James Pujals.
	; Revision: Jan/25/2015. Added marker for automatic title replacement.
	;                        (option --title of IntyBASIC)
	; Revision: Aug/06/2015. Turns off ECS sound. Seed random generator using
	;                        trash in 16-bit RAM. Solved bugs and optimized
	;                        macro for constant multiplication.
	; Revision: Jan/12/2016. Solved bug in PAL detection.
	; Revision: May/03/2016. Changed in _mode_select initialization.
	; Revision: Jul/31/2016. Solved bug in multiplication by 126 and 127.
	; Revision: Sep/08/2016. Now CLRSCR initializes screen position for PRINT,
	;                        this solves bug when user programs goes directly
	;                        to PRINT.
	; Revision: Oct/21/2016. Accelerated MEMSET.
	; Revision: Jan/09/2018. Adjusted PAL/NTSC constant.
	; Revision: Feb/05/2018. Forces initialization of Intellivoice if included.
	;                        So VOICE INIT ceases to be dangerous.
	; Revision: Oct/30/2018. Redesigned PAL/NTSC detection using intvnut code,
	;                        also now compatible with Tutorvision. Reformatted.
	; Revision: Jan/10/2018. Added ECS detection.
	;


    LISTING "off"

;;==========================================================================;;
;; IntyBASIC SDK Library: romseg-bs.mac                                     ;;
;;  Version:    1.2                                                         ;;
;;  Updated:    2026-03-20                                                  ;;
;;--------------------------------------------------------------------------;;
;;  This macro library is used by the IntyBASIC SDK to manage ROM address   ;;
;;  segments and generate statistics on program ROM usage.  It is an        ;;
;;  extension of the "romseg.mac" macro library with added support for      ;;
;;  bank-switching.                                                         ;;
;;                                                                          ;;
;;  The library is based on a similar module created for the P-Machinery    ;;
;;  programming framework, which itself was based on the "CART.MAC" macro   ;;
;;  library originally created by Joe Zbiciak and distributed as part of    ;;
;;  the SDK-1600 development kit.                                           ;;
;;--------------------------------------------------------------------------;;
;;      The file is placed into the public domain by its author.            ;;
;;      All copyrights are hereby relinquished on the routines and data in  ;;
;;      this file.  -- James Pujals (DZ-Jay), 2024-2026                     ;;
;;==========================================================================;;

;; ======================================================================== ;;
;;  ROM MANAGEMENT STRUCTURES                                               ;;
;; ======================================================================== ;;

                ; Internal ROM information structure
_rom            STRUCT  0
@@null          QEQU    0
@@invalid       QEQU    -1

@@legacy        QEQU    0
@@static        QEQU    1
@@dynamic       QEQU    2

@@mapcnt        QEQU    9
@@pgsize        QEQU    4096

@@open          QSET    @@invalid
@@error         QSET    @@null

@@segcnt        QSET    0
@@segs          QSET    0
                ENDS

.ROM            STRUCT  0
@@CurrentSeg    QSET    _rom.invalid    ; No open segment

@@Size          QSET    0
@@Used          QSET    0
@@Available     QSET    0

                ; Initialize segment counters
@@Segments[_rom.legacy ]    QSET    0
@@Segments[_rom.static ]    QSET    0
@@Segments[_rom.dynamic]    QSET    0

                ENDS

_rom_stat       STRUCT  0
@@space         QEQU    "                                                                           " ; 75
@@single        QEQU    "---------------------------------------------------------------------------"
@@double        QEQU    "==========================================================================="
                ENDS


;; ======================================================================== ;;
;;  __rom_raise_error(err, desc)                                            ;;
;;  Generates an assembler error and sets the global error flag.            ;;
;;                                                                          ;;
;;  NOTE:   Both strings must be devoid of semi-colons and commas, or       ;;
;;          Bad Things(tm) may happen during pre-processing.                ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      err         The error message.                                      ;;
;;      desc        Optional error description, or _rom.null if none.       ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 (failed).                                            ;;
;; ======================================================================== ;;
MACRO   __rom_raise_error(err, desc)
;
    LISTING "off"

_rom.error      QSET    _rom.invalid

_rom.err_len    QSET    _rom.null
_rom.err_len    QSET    %desc%

        IF (_rom.err_len <> _rom.null)
            ERR  $(%err%, ": ", %desc%)
        ELSE
            ERR  $(%err%)
        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  __rom_reset_error                                                       ;;
;;  Resets the global error flag.                                           ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      None.                                                               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  0 (no error)                                            ;;
;; ======================================================================== ;;
MACRO   __rom_reset_error
;
_rom.error      QSET    _rom.null
ENDM

;; ======================================================================== ;;
;;  __rom_validate_map(map)                                                 ;;
;;  Validates the requested ROM map.                                        ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      map         The ROM map selected. Valid values are 0 to 7.          ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_validate_map(map)
;
_rom.max        QSET    (_rom.mapcnt - 1)

        IF (((%map%) < 0) OR ((%map%) > _rom.max))
            __rom_raise_error(["Invalid ROM map number (", $#(%map%), ")"], ["Valid maps are from 0 to ", $#(_rom.max), "."])
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_validate_type(type)                                               ;;
;;  Validates the requested segment type symbol.                            ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      type        The segment type to validate.                           ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_validate_type(type)
;
        IF ((CLASSIFY(_rom.%type%) = -10000))
            __rom_raise_error("Invalid ROM segment type \"%type%\".", _rom.null)
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_validate_segment(seg)                                             ;;
;;  Validates the requested segment number to ensure it is supported by the ;;
;;  active memory map.                                                      ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The segment number to validate.                         ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_validate_segment(seg)
;
        IF ((CLASSIFY(_rom.segidx[%seg%]) = -10000))
            __rom_raise_error(["Invalid ROM segment number #", $#(%seg%), " for selected memory map."], _rom.null)
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_validate_seg_bank(seg, bank)                                      ;;
;;  Validates the requested dynamic segment and bank number to ensure it is ;;
;;  supported by the active memory map.                                     ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The segment number to validate, or -1 for the first one.;;
;;      bank        The dynamic segment bank number to validate.            ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_validate_seg_bank(seg, bank)
;
        ; First, check if the map supports dynamic segments at all
        IF (.ROM.Segments[_rom.dynamic] = 0)
                __rom_raise_error("The selected memory map does not support dynamic segments.", _rom.null)
        ENDI

        ; Validate the segment
        IF (_rom.error = _rom.null)
                __rom_validate_segment(%seg%)
        ENDI

        ; Validate the bank
        IF (_rom.error = _rom.null)

_rom.max    QSET    (_rom.bnkcnt[%seg%] - 1)

            IF (((%bank%) < 0) OR ((%bank%) > _rom.max))
                __rom_raise_error(["Invalid bank number #", $#(%bank%), " for dynamic ROM segment #", $#(%seg%)], ["Must be between 0 and ", $#(_rom.max), "."])
            ENDI

        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_validate_segnum(segnum)                                           ;;
;;  Validates the requested internal segment number to ensure that it is    ;;
;;  valid within the active memory map.                                     ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal memory map segment number to validate.     ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_validate_segnum(segnum)
;
        IF _EXPMAC ((CLASSIFY(_rom.t[%segnum%]) = -10000))
            __rom_raise_error(["Unknown internal ROM segment number #", $#(%segnum%), "."], _rom.null)
        ELSE

_rom.max    QSET    (_rom.segcnt - 1)  ; Max internal index

            IF _EXPMAC (((%segnum%) < 0) OR ((%segnum%) > _rom.max))
                __rom_raise_error(["Invalid internal segment number #", $#(%segnum%), " for selected memory map"], ["Must be a value between 0 and ", $#(_rom.max), "."])
            ENDI

        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_assert_setup(label)                                               ;;
;;  Ensures that ROM.Setup has been called.                                 ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      label       A quoted-string containing the label of the asserting   ;;
;;                  macro or function.                                      ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_assert_setup(label)
;
        IF ((CLASSIFY(_rom.init) = -10000))
            __rom_raise_error(["ROM", ".Setup directive must be used before calling ROM.", %label%, "."], _rom.null)
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_assert_romseg_support(label)                                      ;;
;;  Prevents the invocation of a feature that is not supported by the       ;;
;;  legacy memory map when ROM map #0 is selected.                          ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      label       A quoted-string containing the label of the asserting   ;;
;;                  macro or function.                                      ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_assert_romseg_support(label)
;
        IF (_rom.map = 0)
            __rom_raise_error([%label%, " failed"], ["Legacy ROM map #", $#(_rom.map), " does not support it."])
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_assert_def_order(type)                                            ;;
;;  Ensures that segments are defined in the proper order:  all legacy and  ;;
;;  static segments first, followed by all dynamic ones.                    ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      type        The segment type to check.                              ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_assert_def_order(type)
;
_rom.type   QSET    _rom.%type%

        ; Make sure all dynamic segments are defined last
        IF (((_rom.type = _rom.legacy) OR (_rom.type = _rom.static)) AND (.ROM.Segments[_rom.dynamic] > 0))
            __rom_raise_error("Invalid ROM segment definition order", "All static and legacy segments must be defined before any dynamic ones.")
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_segmem_size(segnum)                                               ;;
;;  Computes the total size of a ROM segment.                               ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal segment for which to compute the size.     ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      None.                                                               ;;
;; ======================================================================== ;;
MACRO   __rom_segmem_size(segnum)
;
.ROM.SegSize[%segnum%]  QSET (_rom.e[%segnum%] - _rom.b[%segnum%] + 1)
ENDM

;; ======================================================================== ;;
;;  __rom_segmem_used(segnum)                                               ;;
;;  Computes the usage of a ROM segment.                                    ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal segment for which to compute the usage.    ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      None.                                                               ;;
;; ======================================================================== ;;
MACRO   __rom_segmem_used(segnum)
;
.ROM.SegUsed[%segnum%]  QSET (_rom.pos[%segnum%] - _rom.b[%segnum%])
ENDM

;; ======================================================================== ;;
;;  __rom_segmem_available(segnum)                                          ;;
;;  Computes the available space of a ROM segment.                          ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal segment for which to compute the available ;;
;;                  space.                                                  ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      None.                                                               ;;
;; ======================================================================== ;;
MACRO   __rom_segmem_available(segnum)
;
.ROM.SegAvlb[%segnum%]  QSET (_rom.e[%segnum%] - _rom.pos[%segnum%] + 1)
ENDM

;; ======================================================================== ;;
;;  __rom_calculate_stats                                                   ;;
;;  Computes the total ROM size and usage statistics.                       ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      None.                                                               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      None.                                                               ;;
;; ======================================================================== ;;
MACRO   __rom_calculate_stats
;
_rom.segnum     QSET    0

            REPEAT (_rom.segcnt)

.ROM.Size       SET     (.ROM.Size      + .ROM.SegSize[_rom.segnum])
.ROM.Used       SET     (.ROM.Used      + .ROM.SegUsed[_rom.segnum])
.ROM.Available  SET     (.ROM.Available + .ROM.SegAvlb[_rom.segnum])

_rom.segnum     QSET    (_rom.segnum + 1)

            ENDR
ENDM

;; ======================================================================== ;;
;;  __rom_init_segmem(seg, start, end, page, type)                          ;;
;;  Initializes and configures the requested memory map segment indicated   ;;
;;  by "seg," using the provided arguments.  All internal data structures   ;;
;;  for memory integrity and accounting are also initialized.               ;;
;;                                                                          ;;
;;                                                                          ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The number of the segment to initialize.                ;;
;;      start       The start address of the segment.                       ;;
;;      end         The end address of the segment.                         ;;
;;      page        An optional page number to switch the segment to.       ;;
;;      type        The type of segment:  "legacy," "static," or "dynamic". ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_init_segmem(seg, start, end, page, type)
;
                __rom_validate_type(%type%)
                __rom_assert_def_order(%type%)

        IF (_rom.error = _rom.null)

_rom.type           QSET    _rom.%type%
_rom.num            QSET    _rom.segcnt                 ; New internal segment number
_rom.segcnt         QSET    (_rom.segcnt + 1)           ; Total internal segments (so far)

            ; Keep track of the index for the given segment
            IF ((CLASSIFY(_rom.segidx[%seg%]) = -10000))
_rom.segs           QSET    (_rom.segs + 1)
_rom.segidx[%seg%]  QSET    _rom.num
_rom.bnkcnt[%seg%]  QSET    0
            ENDI

_rom.b   [_rom.num] QSET    %start%                     ; Start address
_rom.e   [_rom.num] QSET    %end%                       ; End address
_rom.p   [_rom.num] QSET    %page%                      ; Page number
_rom.t   [_rom.num] QSET    _rom.type                   ; Segment type

            IF ((%page%) <> _rom.invalid)

_rom.sbase          QSET    (_rom.b[_rom.num] AND $F000)
_rom.send           QSET    (_rom.e[_rom.num] OR  $0FFF)
_rom.spages         QSET    (((_rom.send - _rom.sbase) + 1) / _rom.pgsize)

_rom.pgs [_rom.num] QSET    _rom.spages                 ; Physical pages in segment

                ; For dynamic segments, keep track of
                ; the number of banks.
                IF (_rom.type = _rom.dynamic)
_rom.bnk [_rom.num] QSET    _rom.bnkcnt[%seg%]          ; Logical bank number
_rom.bnkcnt[%seg%]  QSET    (_rom.bnkcnt[%seg%] + 1)    ; Banks in segment
                ENDI

            ELSE

_rom.bnk [_rom.num] QSET    _rom.invalid
_rom.pgs [_rom.num] QSET    _rom.invalid

            ENDI

_rom.seg [_rom.num] QSET    %seg%
_rom.pos [_rom.num] QSET    %start%                     ; Starting position

.ROM.Segments[_rom.type] QSET   (.ROM.Segments[_rom.type] + 1)

            IF (_rom.type <> _rom.legacy)
                ; Initialize accounting statistics
                __rom_segmem_size     (_rom.num)
                __rom_segmem_used     (_rom.num)
                __rom_segmem_available(_rom.num)
            ENDI
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_check_segmem_range(addr, segnum)                                  ;;
;;  Checks an address to make sure it falls within a given ROM segment.     ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      addr        The address to check.                                   ;;
;;      segnum      The internal segment for which to check the range.      ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;;      _rom.ovrflo The number of words in excess.                          ;;
;;      _rom.sidx   The logical segment number.                             ;;
;;      _rom.bidx   The logical bank number.                                ;;
;; ======================================================================== ;;
MACRO   __rom_check_segmem_range(addr, segnum)
;
        IF (_rom.open = %segnum%)
_rom.rbase      QSET    _rom.cb
_rom.rend       QSET    _rom.ce
        ELSE
_rom.rbase      QSET    _rom.b[%segnum%]
_rom.rend       QSET    _rom.e[%segnum%]
        ENDI


        IF _EXPMAC ((%addr%) < _rom.rbase) OR (((%addr%) - 1) > _rom.rend)

_rom.ovrflo     QSET    ((%addr%) - _rom.rend - 1)
_rom.sidx       QSET    _rom.seg[%segnum%]
_rom.bidx       QSET    _rom.bnk[%segnum%]

          ; NOTE: Overflows are significant, so we want to
          ;       display such errors in STDOUT as well.
          IF _EXPMAC (_rom.t[%segnum%] = _rom.dynamic)
            __rom_raise_error(["Dynamic ROM segment overflow in segment #", $#(_rom.sidx), ", bank #", $#(_rom.bidx)], ["Total ", $#(_rom.ovrflo), " words in excess."])

            SMSG $("ERROR: Overflow in dynamic ROM segment #", $#(_rom.sidx), ", bank #", $#(_rom.bidx), ": Total ", $#(_rom.ovrflo), " words in excess.")
          ELSE
            __rom_raise_error(["ROM segment overflow in segment #", $#(_rom.sidx)], ["Total ", $#(_rom.ovrflo), " words in excess."])

            SMSG $("ERROR: Overflow in ROM segment #", $#(_rom.sidx), ": Total ", $#(_rom.ovrflo), " words in excess.")
          ENDI
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_set_pc_addrs(addr, page)                                          ;;
;;  Relocates the program counter to the given address, selecting a         ;;
;;  specific page if requested.                                             ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      addr        The new address to set the program counter.             ;;
;;      page        An optional page to select (or _rom.invalid if none).   ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      None.                                                               ;;
;; ======================================================================== ;;
MACRO   __rom_set_pc_addrs(addr, page)
;
        IF (%page% <> _rom.invalid)

            LISTING "on"
                ; Open segment page
                ORG     %addr%:%page%
            LISTING "prev"

        ELSE

            LISTING "on"
                ; Open segment
                ORG     %addr%
            LISTING "prev"

        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_open_seg(segnum)                                                  ;;
;;  Opens a ROM segment.  If the segment is already open, it checks the     ;;
;;  current program counter to ensure it is still within valid range.       ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal memory map segment to open.                ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_open_seg(segnum)
;
                __rom_reset_error
                __rom_validate_segnum(%segnum%)

        IF _EXPMAC (_rom.error = _rom.null)

            IF _EXPMAC (_rom.open <> %segnum%)

_rom.cb         QSET    _rom.b  [%segnum%]      ; Current base address
_rom.ce         QSET    _rom.e  [%segnum%]      ; Current end address
_rom.cp         QSET    _rom.p  [%segnum%]      ; Current page

_rom.cpos       QSET    _rom.pos[%segnum%]

                __rom_set_pc_addrs(_rom.cpos, _rom.cp)

_rom.open       QSET    %segnum%
.ROM.CurrentSeg QSET    _rom.open

            ELSE

_rom.pc         QSET    $

                ; If the segment is already open, just
                ; verify we're still within in range.
                __rom_check_segmem_range(_rom.pc, %segnum%)

            ENDI

        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_close_seg(segnum)                                                 ;;
;;  Closes an open ROM segment.  It also checks that the current program    ;;
;;  counter falls within the valid range of the open segment.  Nothing will ;;
;;  be done if "segnum" is _rom.invalid.  An error is raised if the given   ;;
;;  segment is not open.                                                    ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal memory map segment to close.               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_close_seg(segnum)
;
                __rom_reset_error

        IF ((%segnum%) <> _rom.invalid)

                __rom_validate_segnum(%segnum%)

          IF (_rom.error = _rom.null)

            IF (_rom.open <> %segnum%)
                IF (_rom.t[%segnum%] = _rom.dynamic)
                  __rom_raise_error("Dynamic ROM segment closure failed", ["Bank #", $#(_rom.bnk[%segnum%]), " is not opened."])
                ELSE
                  __rom_raise_error("ROM segment closure failed", ["Segment #", $#(_rom.seg[%segnum%]), " is not opened."])
                ENDI
            ELSE

_rom.pc             QSET $

              ; Ignore legacy segments
              IF (_rom.t[%segnum%] <> _rom.legacy)

                ; Close segment
                __rom_check_segmem_range(_rom.pc, %segnum%)

                ; Keep track of current segment position
_rom.pos[%segnum%]  QSET _rom.pc

                ; Compute usage statistics
                __rom_segmem_used(%segnum%)
                __rom_segmem_available(%segnum%)

              ENDI

_rom.open           QSET _rom.invalid                   ; Close segment %segnum%
.ROM.CurrentSeg     QSET _rom.open

            ENDI

          ENDI

        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_try_open_seg(segnum, min)                                         ;;
;;  Opens a given ROM segment if it has a minimum of "min" words available. ;;
;;                                                                          ;;
;;  NOTE:   If a ROM segment is currently opened, this macro will not do    ;;
;;          anything.  This lets us chain calls to __rom_try_open_seg() for ;;
;;          all available segments, in order to attempt to find one with    ;;
;;          sufficient capacity.                                            ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      segnum      The internal memory map segment to test and open.       ;;
;;      min         The minimum size required, in 16-bit words.             ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_try_open_seg(segnum, min)
;
        IF _EXPMAC ((_rom.open = _rom.invalid) AND (%segnum% < _rom.segcnt) AND ((_rom.pos[%segnum%] + (%min%)) < _rom.e[%segnum%]))
                __rom_open_seg(%segnum%)
        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_select_segment(seg)                                               ;;
;;  Relocates the program counter to a static ROM segment.  Also closes the ;;
;;  currently open segment, keeping track of its usage.                     ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The static ROM segment to open.                         ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_select_segment(seg)
;
        IF (_rom.error = _rom.null)
                __rom_validate_segment(%seg%)
        ENDI

        IF (_rom.error = _rom.null)

_rom.segnum     QSET    _rom.segidx[%seg%]
_rom.type       QSET    _rom.t[_rom.segnum]

            ; Fail if the segment is dynamic
            IF (_rom.type = _rom.dynamic)
                __rom_raise_error(["Cannot select ROM segment #", $#(%seg%), " without a bank"], "Segment is dynamic.")
            ENDI

            ; Open static segment
            IF (_rom.type = _rom.static)
                __rom_close_seg(_rom.open)
                __rom_open_seg(_rom.segnum)
            ENDI

        ENDI
ENDM

;; ======================================================================== ;;
;;  __rom_switch_mem_page(base, page)                                       ;;
;;  Switches a range of memory addresses to a target page.                  ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      base        The base address of the range to switch.                ;;
;;      page        The target page number.                                 ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   __rom_switch_mem_page(base, page)
;
_rom.b_addr     QSET    ((%base%) AND $F000)
_rom.b_src      QSET    (_rom.b_addr OR $0A50 OR (%page%))
_rom.b_trg      QSET    (_rom.b_addr OR $0FFF)

    LISTING "on"

                MVII    #_rom.b_src, R0                 ; \_ Switch bank: [$s000 - $sFFF] to page
                MVO     R0,     _rom.b_trg              ; /

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  __rom_stats_scale(val, scale)                                           ;;
;;  Returns value "val" scaled by "scale." The formula used for scaling is: ;;
;;                                                                          ;;
;;              return = ceil(val / scale)                                  ;;
;;                     = [((val * base) / scale) + (base - 1)] / base       ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      val         The value to scale.                                     ;;
;;      scale       The scale to apply.                                     ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      ceil(val / scale).                                                  ;;
;; ======================================================================== ;;
MACRO   __rom_stats_scale(val, scale)
    (((((%val%) * 10) / (%scale%)) + 9) / 10)
ENDM

;; ======================================================================== ;;
;;  __rom_stats_draw_line(style, len)                                       ;;
;;  Outputs a horizontal line, useful for displaying tabular information.   ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      style       The line style to draw.  Available values are:          ;;
;;                      single      Single (thin) line.                     ;;
;;                      double      Double (thick) line.                    ;;
;;                                                                          ;;
;;      len         The length of the line to draw, in characters.          ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      A horizontal line in the given style.                               ;;
;; ======================================================================== ;;
MACRO   __rom_stats_draw_line(style, len)
        _rom_stat.%style%[0, ((%len%) - 1)]
ENDM

;; ======================================================================== ;;
;;  __rom_stats_pad_left(str, len)                                          ;;
;;  Outputs a string in a field of "len" characters, justified to the right ;;
;;  and padded on the left with blank spaces.                               ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      str         The string to output.                                   ;;
;;      len         The length of the field, in characters.                 ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      The string, left-padded in the field.                               ;;
;; ======================================================================== ;;
MACRO   __rom_stats_pad_left(str, len)
        $(_rom_stat.space[0, ((%len%) - STRLEN(%str%) - 1)], %str%)
ENDM

;; ======================================================================== ;;
;;  __rom_stats_pad_right(str, len)                                         ;;
;;  Outputs a string in a field of "len" characters, justified to the left  ;;
;;  and padded on the right with blank spaces.                              ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      str         The string to output.                                   ;;
;;      len         The length of the field, in characters.                 ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      The string, right-padded in the field.                              ;;
;; ======================================================================== ;;
MACRO   __rom_stats_pad_right(str, len)
        $(%str%, _rom_stat.space[0, ((%len%) - STRLEN(%str%) - 1)])
ENDM

;; ======================================================================== ;;
;;  ROM.Setup map                                                           ;;
;;  Configures and initializes the memory map indicated by "map."           ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      map         The memory map number to initialize.                    ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.Setup map
;
    LISTING "code"

                __rom_reset_error

        ; Make sure the directive is called only once!
        IF ((CLASSIFY(_rom.init) = -10000))
                __rom_validate_map(%map%)
        ELSE
                __rom_raise_error(["ROM", ".Setup directive must be called only once per program."], _rom.null)
        ENDI

        IF (_rom.error = _rom.null)

_rom.init       QEQU    1
_rom.map        QSET    %map%
_rom.ecs_off    QSET    _rom.null
_rom.extra_rom  QSET    0

            IF (intybasic_ecs)
_rom.ecs_req    QSET    intybasic_ecs
            ELSE
_rom.ecs_req    QSET    _rom.null
            ENDI

            IF (intybasic_jlp)
_rom.jlp_req    QSET    intybasic_jlp
            ELSE
_rom.jlp_req    QSET    _rom.null
            ENDI

            IF (intybasic_cc3 OR intybasic_jlp)
_rom.cart_ram   QSET    1
            ELSE
_rom.cart_ram   QSET    _rom.null
            ENDI

            ; ---------------------------------------------------------
            ; Initialize ROM segments for active memory map.
            ;
            ; NOTE: Define below the segments available for each memory
            ;       map supported.  When defining a map, the following
            ;       rules must be observed:
            ;
            ;         - Map #0 must always be the "legacy" map.
            ;         - All static segments in a map must be defined
            ;           before any dynamic ones.
            ;         - Segment numbers must start at zero.
            ;         - Segment numbers should be defined in order.
            ;         - There must not be gaps in segment numbers.
            ; ---------------------------------------------------------

            ; MAP #0: Legacy memory map wit no ROM management
            IF (_rom.map = 0)
                __rom_init_segmem(0, $5000, $FFFF, _rom.invalid, legacy)
            ENDI

            ; MAP #1: Original Mattel 16K static memory map
            IF (_rom.map = 1)
                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $D000, $DFFF, _rom.invalid, static)
                __rom_init_segmem(2, $F000, $FFFF, _rom.invalid, static)
            ENDI

            ; MAP #2: JLP 42K static memory map
            IF (_rom.map = 2)
_rom.ecs_off    QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $A000, $BFFF, _rom.invalid, static)
                __rom_init_segmem(2, $C040, $FFFF, _rom.invalid, static)

              IF (_rom.jlp_req <> _rom.null)
                __rom_init_segmem(3, $2000, $2FFF, $F,           static)
                __rom_init_segmem(4, $7000, $7FFF, $F,           static)
              ELSE
                __rom_init_segmem(3, $2100, $2FFF, _rom.invalid, static)
                __rom_init_segmem(4, $7100, $7FFF, _rom.invalid, static)
              ENDI

                __rom_init_segmem(5, $4810, $4FFF, _rom.invalid, static)
            ENDI

            ; MAP #3: Dynamic bank-switching 98K memory map - 4K banks
            IF (_rom.map = 3)
_rom.ecs_off    QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $A000, $BFFF, _rom.invalid, static)
                __rom_init_segmem(2, $C040, $FFFF, _rom.invalid, static)
                __rom_init_segmem(3, $2000, $2FFF, $F,           static)
                __rom_init_segmem(4, $4810, $4FFF, _rom.invalid, static)

_rom.dynseg     QSET    _rom.segcnt

                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $1, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $2, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $3, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $4, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $5, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $6, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $7, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $8, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $9, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $A, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $B, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $C, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $D, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $E, dynamic)
                __rom_init_segmem(_rom.dynseg, $7000, $7FFF, $F, dynamic)
            ENDI

            ; MAP #4: Dynamic bank-switching 154K memory map - 8K banks
            IF (_rom.map = 4)
_rom.ecs_off    QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $A000, $BFFF, _rom.invalid, static)
                __rom_init_segmem(2, $C040, $DFFF, _rom.invalid, static)
                __rom_init_segmem(3, $2000, $2FFF, $F,           static)
                __rom_init_segmem(4, $7000, $7FFF, $F,           static)
                __rom_init_segmem(5, $4810, $4FFF, _rom.invalid, static)

_rom.dynseg     QSET    _rom.segcnt

                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $0, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $2, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $3, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $4, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $5, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $6, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $7, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $8, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $9, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $A, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $B, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $C, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $D, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $E, dynamic)
                __rom_init_segmem(_rom.dynseg, $E000, $FFFF, $F, dynamic)
            ENDI

            ; MAP #5: Dynamic bank-switching 254K memory map - 16K banks
            IF (_rom.map = 5)
_rom.ecs_off    QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $A000, $BFFF, _rom.invalid, static)
                __rom_init_segmem(2, $2000, $2FFF, $F,           static)
                __rom_init_segmem(3, $7000, $7FFF, $F,           static)
                __rom_init_segmem(4, $4810, $4FFF, _rom.invalid, static)

_rom.dynseg     QSET    _rom.segcnt

                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $0, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $2, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $3, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $4, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $5, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $6, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $7, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $8, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $9, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $A, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $B, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $C, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $D, dynamic)
                __rom_init_segmem(_rom.dynseg, $C040, $FFFF, $E, dynamic)
            ENDI

            ; MAP #6: Dynamic bank-switching 256K map -- 2 dynamic segments
            IF (_rom.map = 6)
_rom.ecs_off    QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $C040, $DFFF, _rom.invalid, static)

                __rom_init_segmem(2, $A000, $BFFF, $0,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $1,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $2,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $3,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $4,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $5,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $6,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $7,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $8,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $9,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $A,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $B,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $C,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $D,           dynamic)
                __rom_init_segmem(2, $A000, $BFFF, $E,           dynamic)

                __rom_init_segmem(3, $E000, $FFFF, $0,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $2,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $3,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $4,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $5,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $6,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $7,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $8,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $9,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $A,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $B,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $C,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $D,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $E,           dynamic)
                __rom_init_segmem(3, $E000, $FFFF, $F,           dynamic)
            ENDI


            ; MAP #7: Dynamic bank-switching 238K map -- 4 dynamic segments
            IF (_rom.map = 7)
_rom.ecs_off    QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $2000, $2FFF, $F,           static)
                __rom_init_segmem(2, $4810, $4FFF, _rom.invalid, static)

                __rom_init_segmem(3, $7000, $7FFF, $1,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $2,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $3,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $4,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $5,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $6,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $7,           dynamic)
                __rom_init_segmem(3, $7000, $7FFF, $8,           dynamic)

                __rom_init_segmem(4, $A000, $BFFF, $0,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $1,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $2,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $3,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $4,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $5,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $6,           dynamic)
                __rom_init_segmem(4, $A000, $BFFF, $7,           dynamic)

                __rom_init_segmem(5, $C040, $DFFF, $0,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $1,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $2,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $3,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $4,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $5,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $6,           dynamic)
                __rom_init_segmem(5, $C040, $DFFF, $7,           dynamic)

                __rom_init_segmem(6, $E000, $FFFF, $0,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $2,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $3,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $4,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $5,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $6,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $7,           dynamic)
                __rom_init_segmem(6, $E000, $FFFF, $8,           dynamic)
            ENDI

            ; MAP #8: 50K static memory map
            IF (_rom.map = 8)
_rom.extra_rom  QSET    1

                __rom_init_segmem(0, $5000, $6FFF, _rom.invalid, static)
                __rom_init_segmem(1, $A000, $BFFF, _rom.invalid, static)
                __rom_init_segmem(2, $C040, $FFFF, _rom.invalid, static)
                __rom_init_segmem(3, $2100, $2FFF, _rom.invalid, static)
                __rom_init_segmem(4, $7100, $7FFF, _rom.invalid, static)

                __rom_init_segmem(5, $4810, $4FFF, _rom.invalid, static)
                __rom_init_segmem(6, $8040, $9FFF, _rom.invalid, static)
            ENDI

        ENDI

        ; Check if cartridge RAM conflicts with extra ROM at $8040
        IF (_rom.cart_ram AND _rom.extra_rom)
          __rom_raise_error(["Map #", $#(_rom.map), " is not compatible with JLP or CC3 cartridge RAM."], _rom.null)

          SMSG $("ERROR: Map #", $#(_rom.map), " is not compatible with JLP or CC3 cartridge RAM.")
        ENDI

        IF (_rom.error = _rom.null)

                ; Disable ECS in advanced maps and when ECS is used.
            IF ((_rom.ecs_off <> _rom.null) OR (_rom.ecs_req))
                __rom_set_pc_addrs($4800, _rom.invalid) ; Set up bootstrap hook

                __rom_switch_mem_page($2000, $F)        ; \
                __rom_switch_mem_page($7000, $F)        ;  > Switch off ECS ROMs
                __rom_switch_mem_page($E000, $F)        ; /

                B       $1041                           ; resume boot
            ENDI

                ; Initialize ROM base to segment #0
                ;   ($5000 - $6FFF in all maps)
                __rom_open_seg(0)

                ; ------------------------------------------------
                ; Configure the ROM header (Universal Data Block)
                ; ------------------------------------------------
                BIDECLE _ZERO           ; MOB picture base
                BIDECLE _ZERO           ; Process table
                BIDECLE _MAIN           ; Program start
                BIDECLE _ZERO           ; Background base image
                BIDECLE _ONES           ; GRAM
                BIDECLE _TITLE          ; Cartridge title and date
                DECLE   $03C0           ; No ECS title, jump to code after title,
                                        ; ... no clicks

_ZERO:          DECLE   $0000           ; Border control
                DECLE   $0000           ; 0 = color stack, 1 = f/b mode

_ONES:          DECLE   $0001, $0001    ; Initial color stack 0 and 1: Blue
                DECLE   $0001, $0001    ; Initial color stack 2 and 3: Blue
                DECLE   $0001           ; Initial border color: Blue

        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.SelectDefaultSegment                                                ;;
;;  Relocates the program counter to the default ROM segment (#0).  Also    ;;
;;  closes the currently open segment, keeping track of its usage.          ;;
;;                                                                          ;;
;;  The macro will do nothing when the legacy map (#0) is selected.         ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      None.                                                               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.SelectDefaultSegment
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_setup("SelectDefaultSegment")

        IF (_rom.error = _rom.null)

            ; Ignore when the legacy map is selected
            IF (_rom.map > 0)
                __rom_select_segment(0)
            ENDI

        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.SelectSegment seg                                                   ;;
;;  Relocates the program counter to a static ROM segment.  Also closes the ;;
;;  currently open segment, keeping track of its usage.                     ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The static ROM segment to open.                         ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.SelectSegment seg
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_romseg_support("Segment selection")
                __rom_assert_setup("SelectSegment")

        IF (_rom.error = _rom.null)
                __rom_select_segment(%seg%)
        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.SelectBank seg, bank                                                ;;
;;  Relocates the program counter to a dynamic ROM segment bank.  Also      ;;
;;  closes the currently open segment, keeping track of its usage.          ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The dynamic ROM segment, or -1 for the first one.       ;;
;;      bank        The segment bank number to open.                        ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.SelectBank seg, bank
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_romseg_support("Dynamic segment bank selection")
                __rom_assert_setup("SelectBank")

        IF (_rom.error = _rom.null)

            ; Determine the logical segment number
            IF ((%seg%) = _rom.invalid)
_rom.num        QSET    .ROM.Segments[_rom.static]
            ELSE
_rom.num        QSET    %seg%
            ENDI

_rom.type       QSET    _rom.t[_rom.num]

            ; Fail if the segment is not dynamic
            IF (_rom.type <> _rom.dynamic)
                __rom_raise_error(["Cannot select bank on ROM segment #", $#(_rom.num)], "Segment is not dynamic.")
            ENDI

            ; Validate the segment and bank
            IF (_rom.error = _rom.null)
                __rom_validate_seg_bank(_rom.num, %bank%)
            ENDI

            IF (_rom.error = _rom.null)

_rom.segnum     QSET    (_rom.segidx[_rom.num] + (%bank%))

              IF (_rom.segnum <> _rom.open)
                ; Open dynamic segment bank
                IF (_rom.error = _rom.null)
                  __rom_close_seg(_rom.open)
                  __rom_open_seg(_rom.segnum)
                ENDI
              ENDI

            ENDI

        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.AutoSelectSegment min                                               ;;
;;  Finds a static ROM segment with the specified minimum available         ;;
;;  capacity, and relocates the program counter to it.  Also closes the     ;;
;;  currently open segment, keeping track of its usage statistics.          ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      min         The minimum capacity required, in 16-bit words.         ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.AutoSelectSegment min
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_romseg_support("Automatic segment selection")
                __rom_assert_setup("AutoSelectSegment")

        IF (_rom.error = _rom.null)
                __rom_close_seg(_rom.open)
        ENDI

        IF (_rom.error = _rom.null)

_rom.segnum     QSET    0

            REPEAT (.ROM.Segments[_rom.static])
                __rom_try_open_seg(_rom.segnum, %min%)

_rom.segnum     QSET    (_rom.segnum + 1)
            ENDR

            ; Fail if no segment was found with enough space
            IF (_rom.open = _rom.invalid)
                __rom_raise_error("Automatic ROM segment selection failed", ["Could not find a suitable segment with ", $#(%min%), " words available."])
            ENDI

        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.SwitchBank seg, bank                                                ;;
;;  Switches a dynamic ROM segment to the requested bank.                   ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      seg         The dynamic ROM segment, or -1 for the first one.       ;;
;;      bank        The dynamic ROM segment bank number to activate.        ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.SwitchBank seg, bank
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_romseg_support("Automatic segment selection")
                __rom_assert_setup("SwitchBank")

        IF (_rom.error = _rom.null)

            ; Determine the logical segment number
            IF ((%seg%) = _rom.invalid)
_rom.num        QSET    .ROM.Segments[_rom.static]
            ELSE
_rom.num        QSET    %seg%
            ENDI

_rom.type       QSET    _rom.t[_rom.num]

            ; Fail if the segment is not dynamic
            IF (_rom.type <> _rom.dynamic)
                __rom_raise_error(["Cannot switch bank on ROM segment #", $#(_rom.num)], "Segment is not dynamic.")
            ENDI

            ; Validate the segment and bank
            IF (_rom.error = _rom.null)
                __rom_validate_seg_bank(_rom.num, %bank%)
            ENDI

            IF (_rom.error = _rom.null)

_rom.segnum     QSET    (_rom.segidx[_rom.num] + (%bank%))

                ; Initialize REPEAT loop symbols
_rom.r_pgs      QSET    _rom.pgs[_rom.segnum]
_rom.r_addr     QSET    _rom.b  [_rom.segnum]
_rom.r_page     QSET    _rom.p  [_rom.segnum]

                ; Switch the physical pages that comprise
                ; the logical segment bank.
                REPEAT (_rom.r_pgs)
                    __rom_switch_mem_page(_rom.r_addr, _rom.r_page)
_rom.r_addr         QSET    (_rom.r_addr + _rom.pgsize)
                ENDR

            ENDI

        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.SwitchDefaultBank                                                   ;;
;;  Switches all dynamic ROM segments their default bank (#0). This ensures ;;
;;  that segments larger than 4K are properly initialized..                 ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      None.                                                               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.SwitchDefaultBank
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_setup("SwitchDefaultBank")

      IF (_rom.error = _rom.null)

        IF (_rom.map > 0)
_rom.idx        QSET    .ROM.Segments[_rom.static]
_rom.cnt        QSET    (_rom.segs - _rom.idx)

          IF (_rom.cnt > 0)
            REPEAT (_rom.cnt)

                ROM.SwitchBank _rom.idx, 0

_rom.idx        QSET    (_rom.idx + 1)
            ENDR

          ENDI
        ENDI

      ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.End                                                                 ;;
;;  Closes any open ROM segment, reports usage statistics, and finalizes    ;;
;;  the program.                                                            ;;
;;                                                                          ;;
;;  This macro must be called at the very end of the program.               ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      None.                                                               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      _rom.error  -1 on failure.                                          ;;
;; ======================================================================== ;;
MACRO   ROM.End
;
    LISTING "code"

                __rom_reset_error
                __rom_assert_setup("End")

        IF (_rom.error = _rom.null)
                __rom_close_seg(_rom.open)

            ; The legacy map does not support usage statistics
            IF (_rom.map > 0)
                __rom_calculate_stats
            ENDI
        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  ROM.OutputRomStats                                                      ;;
;;  Outputs ROM usage statistics to STDOUT and to the listing file.         ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      None.                                                               ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      ROM usage statistics.                                               ;;
;; ======================================================================== ;;
MACRO   ROM.OutputRomStats
;
    LISTING "code"

_rom.hdr_len    QSET    55
_rom.fld_ttl    QSET    15
_rom.fld_mem    QSET    7
_rom.fld_bnk    QSET    3
_rom.fld_siz    QSET    4
_rom.fld_avl    QSET    8
_rom.scale      QSET    1024

_rom.static_sz  QSET    0
_rom.static_us  QSET    0
_rom.static_av  QSET    0

      IF (_rom.map > 0)

                ; Draw header
                SMSG ""
                SMSG $("ROM USAGE (MAP #", $#(_rom.map), "):")
                SMSG    $("    ", __rom_stats_draw_line(double, _rom.hdr_len))
                SMSG    $("    ", "    Segment        Size       Used      Available")
                SMSG    $("    ", __rom_stats_draw_line(double, _rom.hdr_len))

_rom.idx        QSET    0
_rom.cnt        QSET    .ROM.Segments[_rom.static]

        ; Static segments
        REPEAT (_rom.cnt)
_rom.segnum     QSET    _rom.segidx[_rom.idx]

_rom.size       QSET    .ROM.SegSize[_rom.segnum]
_rom.used       QSET    .ROM.SegUsed[_rom.segnum]
_rom.avlb       QSET    .ROM.SegAvlb[_rom.segnum]

_rom.size       QSET    __rom_stats_scale(_rom.size, _rom.scale)    ; Scaled to 1K

                ; Static ROM segment stats
                SMSG    $("    ", "Static Seg #", $#(_rom.idx), "     ", __rom_stats_pad_left($#(_rom.size), _rom.fld_siz), "K     ", __rom_stats_pad_left($#(_rom.used), _rom.fld_mem), "  ", __rom_stats_pad_left($#(_rom.avlb), _rom.fld_avl), " words")

_rom.static_sz  QSET    (_rom.static_sz + _rom.size)
_rom.static_us  QSET    (_rom.static_us + _rom.used)
_rom.static_av  QSET    (_rom.static_av + _rom.avlb)

_rom.idx        QSET    (_rom.idx + 1)
        ENDR

_rom.cnt        QSET    (_rom.segs - _rom.idx)

        ; Report static sub-total if there are dynamic segments.
        ; (When there are no dynamic segments, the final account
        ; is the total for static segments.)
        IF (_rom.cnt > 0)
                ; Draw footer
                SMSG    $("    ", __rom_stats_draw_line(single, _rom.hdr_len))
                SMSG    $("    ", __rom_stats_pad_left("SUB-TOTAL:", _rom.fld_ttl), "   ", __rom_stats_pad_left($#(_rom.static_sz), _rom.fld_siz), "K     ", __rom_stats_pad_left($#(_rom.static_us), _rom.fld_mem), "  ", __rom_stats_pad_left($#(_rom.static_av), _rom.fld_avl), " words")
        ENDI

        ; Dynamic segments
        REPEAT (_rom.cnt)
_rom.segnum     QSET    _rom.segidx[_rom.idx]

                ; Dynamic ROM segment header
                SMSG    $("    ", __rom_stats_draw_line(single, _rom.hdr_len))
                SMSG    $("    ", "Dynamic Seg #", $#(_rom.idx), ":")

_rom.bidx       QSET    0
_rom.bcnt       QSET    _rom.bnkcnt[_rom.idx]

            ; Dynamic segment banks
            REPEAT (_rom.bcnt)

_rom.segnum     QSET    (_rom.segidx[_rom.idx] + _rom.bidx)

_rom.size       QSET    .ROM.SegSize[_rom.segnum]
_rom.used       QSET    .ROM.SegUsed[_rom.segnum]
_rom.avlb       QSET    .ROM.SegAvlb[_rom.segnum]

_rom.size       QSET    __rom_stats_scale(_rom.size, _rom.scale)    ; Scaled to 1K

                SMSG    $("    ", "       Bank #", __rom_stats_pad_right($#(_rom.bidx), _rom.fld_bnk), "  ", __rom_stats_pad_left($#(_rom.size), _rom.fld_siz), "K     ", __rom_stats_pad_left($#(_rom.used), _rom.fld_mem), "  ", __rom_stats_pad_left($#(_rom.avlb), _rom.fld_avl), " words")

_rom.bidx       QSET    (_rom.bidx + 1)
            ENDR

_rom.idx        QSET    (_rom.idx + 1)
        ENDR

_rom.size       QSET    __rom_stats_scale(.ROM.Size, _rom.scale)    ; Scaled to 1K

                ; Draw footer
                SMSG    $("    ", __rom_stats_draw_line(double, _rom.hdr_len))
                SMSG    $("    ", __rom_stats_pad_left("TOTAL:", _rom.fld_ttl), "   ", __rom_stats_pad_left($#(_rom.size), _rom.fld_siz), "K     ", __rom_stats_pad_left($#(.ROM.Used), _rom.fld_mem), "  ", __rom_stats_pad_left($#(.ROM.Available), _rom.fld_avl), " words")
                SMSG    $("    ", __rom_stats_draw_line(double, _rom.hdr_len))
                SMSG ""

      ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  EOF: romseg-bs.mac                                                      ;;
;; ======================================================================== ;;

    LISTING "prev"

	ROM.Setup intybasic_map

	; This macro will 'eat' SRCFILE directives if the assembler doesn't support the directive.
	IF ( DEFINED __FEATURE.SRCFILE ) = 0
	    MACRO SRCFILE x, y
	    ; macro must be non-empty, but a comment works fine.
	    ENDM
	ENDI

CLRSCR:	MVII #$200,R4		; Used also for CLS
	MVO R4,_screen		; Set up starting screen position for PRINT
	MVII #$F0,R1
FILLZERO:
	CLRR R0
MEMSET:
	SARC R1,2
	BNOV $+4
	MVO@ R0,R4
	MVO@ R0,R4
	BNC $+3
	MVO@ R0,R4
	BEQ $+7
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	DECR R1
	BNE $-5
	JR R5

	;
	; Title, Intellivision EXEC will jump over it and start
	; execution directly in _MAIN
	;
	; Note mark is for automatic replacement by IntyBASIC
_TITLE:
	BYTE 126,'IntyBASIC program',0

	;
	; Main program
	;
_MAIN:
	DIS			; Disable interrupts
	MVII #STACK,R6

    ROM.SwitchDefaultBank

	;
	; Clean memory
	;
	CALL CLRSCR		; Clean up screen, right here to avoid brief
				; screen display of title in Sears Intellivision.
	MVII #$00e,R1		; 14 of sound (ECS)
	MVII #$0f0,R4		; ECS PSG
	CALL FILLZERO
	MVII #$0fe,R1		; 240 words of 8 bits plus 14 of sound
	MVII #$100,R4		; 8-bit scratch RAM
	CALL FILLZERO

	; Seed random generator using 16 bit RAM (not cleared by EXEC)
	CLRR R0
	MVII #$02F0,R4
	MVII #$0110/4,R1	; Includes phantom memory for extra randomness
_MAIN4:				; This loop is courtesy of GroovyBee
	ADD@ R4,R0
	ADD@ R4,R0
	ADD@ R4,R0
	ADD@ R4,R0
	DECR R1
	BNE _MAIN4
	MVO R0,_rand

	MVII #$058,R1		; 88 words of 16 bits
	MVII #$308,R4		; 16-bit scratch RAM
	CALL FILLZERO

    IF intybasic_jlp
	MVII #$1F40,R1		; Words of 16 bits
	MVII #$8040,R4		; 16-bit scratch RAM
	CALL FILLZERO
    ENDI
    IF intybasic_cc3
	MVII #$1F40,R1		; Words of 16 bits
	MVII #intybasic_cc3*256+$40,R4	; 16-bit scratch RAM
	CALL FILLZERO
    ENDI

	; PAL/NTSC detect
	CALL _set_isr
	DECLE _pal1
	EIS
	DECR PC			; This is a kind of HALT instruction

	; First interrupt may come at a weird time on Tutorvision, or
	; if other startup timing changes.
_pal1:	SUBI #8,R6		; Drop interrupt stack.
	CALL _set_isr
	DECLE _pal2
	DECR PC

	; Second interrupt is safe for initializing MOBs.
	; We will know the screen is off after this one fires.
_pal2:	SUBI #8,R6		; Drop interrupt stack.
	CALL _set_isr
	DECLE _pal3
	; clear MOBs
	CLRR R0
	CLRR R4
	MVII #$18,R2
_pal2_lp:
	MVO@ R0,R4
	DECR R2
	BNE _pal2_lp
	MVO R0,$30		; Reset horizontal delay register
	MVO R0,$31		; Reset vertical delay register

	MVII #-1100,R2		; PAL/NTSC threshold
_pal2_cnt:
	INCR R2
	B _pal2_cnt

	; The final count in R2 will either be negative or positive.
	; If R2 is still -ve, NTSC; else PAL.
_pal3:	SUBI #8,R6		; Drop interrupt stack.
	RLC R2,1
	RLC R2,1
	ANDI #1,R2		; 1 = NTSC, 0 = PAL

	MVII #$55,R1
	MVO R1,$4040
	MVII #$AA,R1
	MVO R1,$4041
	MVI $4040,R1
	CMPI #$55,R1
	BNE _ecs1
	MVI $4041,R1
	CMPI #$AA,R1
	BNE _ecs1
	ADDI #2,R2		; ECS detected flag
_ecs1:
	MVO R2,_ntsc

	CALL _set_isr
	DECLE _int_vector

	CALL CLRSCR		; Because _screen was reset to zero
	CALL _wait
	CALL _init_music
	MVII #2,R0		; Color Stack mode
	MVO R0,_mode_select
	MVII #$038,R0
	MVO R0,$01F8		; Configures sound
	MVO R0,$00F8		; Configures sound (ECS)
	CALL IV_INIT_and_wait	; Setup Intellivoice

;* ======================================================================== *;
;*  These routines are placed into the public domain by their author.  All  *;
;*  copyright rights are hereby relinquished on the routines and data in    *;
;*  this file.  -- James Pujals (DZ-Jay), 2014                              *;
;* ======================================================================== *;

; Modified by Oscar Toledo G. (nanochess), Aug/06/2015
; * Tested all multiplications with automated test.
; * Accelerated multiplication by 7,14,15,28,31,60,62,63,112,120,124
; * Solved bug in multiplication by 23,39,46,47,55,71,78,79,87,92,93,94,95,103,110,111,119
; * Improved sequence of instructions to be more interruptible.

;; ======================================================================== ;;
;;  MULT reg, tmp, const                                                    ;;
;;  Multiplies "reg" by constant "const" and using "tmp" for temporary      ;;
;;  calculations.  The result is placed in "reg."  The multiplication is    ;;
;;  performed by an optimal combination of shifts, additions, and           ;;
;;  subtractions.                                                           ;;
;;                                                                          ;;
;;  NOTE:   The resulting contents of the "tmp" are undefined.              ;;
;;                                                                          ;;
;;  ARGUMENTS                                                               ;;
;;      reg         A register containing the multiplicand.                 ;;
;;      tmp         A register for temporary calculations.                  ;;
;;      const       The constant multiplier.                                ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      reg         Output value.                                           ;;
;;      tmp         Trashed.                                                ;;
;;      .ERR.Failed True if operation failed.                               ;;
;; ======================================================================== ;;
MACRO   MULT reg, tmp, const
;
    LISTING "code"

_mul.const      QSET    %const%
_mul.done       QSET    0

        IF (%const% > $7F)
_mul.const      QSET    (_mul.const SHR 1)
                SLL     %reg%,  1
        ENDI

        ; Multiply by $00 (0)
        IF (_mul.const = $00)
_mul.done       QSET    -1
                CLRR    %reg%
        ENDI

        ; Multiply by $01 (1)
        IF (_mul.const = $01)
_mul.done       QSET    -1
                ; Nothing to do
        ENDI

        ; Multiply by $02 (2)
        IF (_mul.const = $02)
_mul.done       QSET    -1
                SLL     %reg%,  1
        ENDI

        ; Multiply by $03 (3)
        IF (_mul.const = $03)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $04 (4)
        IF (_mul.const = $04)
_mul.done       QSET    -1
                SLL     %reg%,  2
        ENDI

        ; Multiply by $05 (5)
        IF (_mul.const = $05)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $06 (6)
        IF (_mul.const = $06)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $07 (7)
        IF (_mul.const = $07)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $08 (8)
        IF (_mul.const = $08)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
        ENDI

        ; Multiply by $09 (9)
        IF (_mul.const = $09)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $0A (10)
        IF (_mul.const = $0A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $0B (11)
        IF (_mul.const = $0B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $0C (12)
        IF (_mul.const = $0C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $0D (13)
        IF (_mul.const = $0D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $0E (14)
        IF (_mul.const = $0E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $0F (15)
        IF (_mul.const = $0F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $10 (16)
        IF (_mul.const = $10)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
        ENDI

        ; Multiply by $11 (17)
        IF (_mul.const = $11)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $12 (18)
        IF (_mul.const = $12)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $13 (19)
        IF (_mul.const = $13)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $14 (20)
        IF (_mul.const = $14)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $15 (21)
        IF (_mul.const = $15)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $16 (22)
        IF (_mul.const = $16)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $17 (23)
        IF (_mul.const = $17)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $18 (24)
        IF (_mul.const = $18)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $19 (25)
        IF (_mul.const = $19)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $1A (26)
        IF (_mul.const = $1A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $1B (27)
        IF (_mul.const = $1B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $1C (28)
        IF (_mul.const = $1C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $1D (29)
        IF (_mul.const = $1D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $1E (30)
        IF (_mul.const = $1E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $1F (31)
        IF (_mul.const = $1F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $20 (32)
        IF (_mul.const = $20)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
        ENDI

        ; Multiply by $21 (33)
        IF (_mul.const = $21)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $22 (34)
        IF (_mul.const = $22)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $23 (35)
        IF (_mul.const = $23)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $24 (36)
        IF (_mul.const = $24)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $25 (37)
        IF (_mul.const = $25)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $26 (38)
        IF (_mul.const = $26)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $27 (39)
        IF (_mul.const = $27)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $28 (40)
        IF (_mul.const = $28)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $29 (41)
        IF (_mul.const = $29)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $2A (42)
        IF (_mul.const = $2A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $2B (43)
        IF (_mul.const = $2B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $2C (44)
        IF (_mul.const = $2C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $2D (45)
        IF (_mul.const = $2D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $2E (46)
        IF (_mul.const = $2E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR	%tmp%,  %reg%
        ENDI

        ; Multiply by $2F (47)
        IF (_mul.const = $2F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR	%tmp%,  %reg%
        ENDI

        ; Multiply by $30 (48)
        IF (_mul.const = $30)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $31 (49)
        IF (_mul.const = $31)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $32 (50)
        IF (_mul.const = $32)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $33 (51)
        IF (_mul.const = $33)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $34 (52)
        IF (_mul.const = $34)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $35 (53)
        IF (_mul.const = $35)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $36 (54)
        IF (_mul.const = $36)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $37 (55)
        IF (_mul.const = $37)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
		SLL	%reg%,	1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $38 (56)
        IF (_mul.const = $38)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $39 (57)
        IF (_mul.const = $39)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $3A (58)
        IF (_mul.const = $3A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $3B (59)
        IF (_mul.const = $3B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $3C (60)
        IF (_mul.const = $3C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $3D (61)
        IF (_mul.const = $3D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $3E (62)
        IF (_mul.const = $3E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $3F (63)
        IF (_mul.const = $3F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $40 (64)
        IF (_mul.const = $40)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  2
        ENDI

        ; Multiply by $41 (65)
        IF (_mul.const = $41)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $42 (66)
        IF (_mul.const = $42)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $43 (67)
        IF (_mul.const = $43)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $44 (68)
        IF (_mul.const = $44)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $45 (69)
        IF (_mul.const = $45)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $46 (70)
        IF (_mul.const = $46)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $47 (71)
        IF (_mul.const = $47)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $48 (72)
        IF (_mul.const = $48)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $49 (73)
        IF (_mul.const = $49)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $4A (74)
        IF (_mul.const = $4A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $4B (75)
        IF (_mul.const = $4B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $4C (76)
        IF (_mul.const = $4C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $4D (77)
        IF (_mul.const = $4D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $4E (78)
        IF (_mul.const = $4E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $4F (79)
        IF (_mul.const = $4F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $50 (80)
        IF (_mul.const = $50)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $51 (81)
        IF (_mul.const = $51)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $52 (82)
        IF (_mul.const = $52)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $53 (83)
        IF (_mul.const = $53)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $54 (84)
        IF (_mul.const = $54)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $55 (85)
        IF (_mul.const = $55)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $56 (86)
        IF (_mul.const = $56)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $57 (87)
        IF (_mul.const = $57)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR    %reg%,	%tmp%
                SLL     %reg%,  2
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $58 (88)
        IF (_mul.const = $58)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $59 (89)
        IF (_mul.const = $59)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $5A (90)
        IF (_mul.const = $5A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $5B (91)
        IF (_mul.const = $5B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $5C (92)
        IF (_mul.const = $5C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $5D (93)
        IF (_mul.const = $5D)
_mul.done       QSET    -1
		MOVR	%reg%,	%tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $5E (94)
        IF (_mul.const = $5E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $5F (95)
        IF (_mul.const = $5F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                ADDR	%reg%,	%reg%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $60 (96)
        IF (_mul.const = $60)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $61 (97)
        IF (_mul.const = $61)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $62 (98)
        IF (_mul.const = $62)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $63 (99)
        IF (_mul.const = $63)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $64 (100)
        IF (_mul.const = $64)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $65 (101)
        IF (_mul.const = $65)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $66 (102)
        IF (_mul.const = $66)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $67 (103)
        IF (_mul.const = $67)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $68 (104)
        IF (_mul.const = $68)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $69 (105)
        IF (_mul.const = $69)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $6A (106)
        IF (_mul.const = $6A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $6B (107)
        IF (_mul.const = $6B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $6C (108)
        IF (_mul.const = $6C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $6D (109)
        IF (_mul.const = $6D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $6E (110)
        IF (_mul.const = $6E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $6F (111)
        IF (_mul.const = $6F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
		SUBR	%tmp%,	%reg%
        ENDI

        ; Multiply by $70 (112)
        IF (_mul.const = $70)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $71 (113)
        IF (_mul.const = $71)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $72 (114)
        IF (_mul.const = $72)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $73 (115)
        IF (_mul.const = $73)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $74 (116)
        IF (_mul.const = $74)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $75 (117)
        IF (_mul.const = $75)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $76 (118)
        IF (_mul.const = $76)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $77 (119)
        IF (_mul.const = $77)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $78 (120)
        IF (_mul.const = $78)
_mul.done       QSET    -1
                SLL     %reg%,  2
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $79 (121)
        IF (_mul.const = $79)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $7A (122)
        IF (_mul.const = $7A)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $7B (123)
        IF (_mul.const = $7B)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  1
                ADDR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $7C (124)
        IF (_mul.const = $7C)
_mul.done       QSET    -1
                SLL     %reg%,  2
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $7D (125)
        IF (_mul.const = $7D)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SUBR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
		ADDR	%reg%,	%reg%
                ADDR    %tmp%,  %reg%
        ENDI

        ; Multiply by $7E (126)
        IF (_mul.const = $7E)
_mul.done       QSET    -1
                SLL     %reg%,  1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  2
                SUBR    %tmp%,  %reg%
        ENDI

        ; Multiply by $7F (127)
        IF (_mul.const = $7F)
_mul.done       QSET    -1
                MOVR    %reg%,  %tmp%
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  2
                SLL     %reg%,  1
                SUBR    %tmp%,  %reg%
        ENDI

        IF  (_mul.done = 0)
            ERR $("Invalid multiplication constant \'%const%\', must be between 0 and ", $#($7F), ".")
        ENDI

    LISTING "prev"
ENDM

;; ======================================================================== ;;
;;  EOF: pm:mac:lang:mult                                                   ;;
;; ======================================================================== ;;

	; IntyBASIC compiler v1.5.2 Nov/28/2025
	;FILE MiNTY.bas
	;[1] ' =========================================================================
	SRCFILE "MiNTY.bas",1
	;[2] ' IntyBASIC SDK Project: MiNTY firmware
	SRCFILE "MiNTY.bas",2
	;[3] ' -------------------------------------------------------------------------
	SRCFILE "MiNTY.bas",3
	;[4] '     Programmer: Yannick Erb
	SRCFILE "MiNTY.bas",4
	;[5] '     Created:    2026-13-05
	SRCFILE "MiNTY.bas",5
	;[6] '     Updated:    2026-19-05
	SRCFILE "MiNTY.bas",6
	;[7] '
	SRCFILE "MiNTY.bas",7
	;[8] ' -------------------------------------------------------------------------
	SRCFILE "MiNTY.bas",8
	;[9] ' History:
	SRCFILE "MiNTY.bas",9
	;[10] ' 2026-13-05 - MiNTY project created.
	SRCFILE "MiNTY.bas",10
	;[11] ' 2026-18-05 - Clean up all magic number, wrote abstracted interface with PI
	SRCFILE "MiNTY.bas",11
	;[12] ' 2026-19-05 - Reworked file display routine
	SRCFILE "MiNTY.bas",12
	;[13] ' =========================================================================
	SRCFILE "MiNTY.bas",13
	;[14] 
	SRCFILE "MiNTY.bas",14
	;[15]     ASM MEMATTR $8000, $9fff, "+RWN"
	SRCFILE "MiNTY.bas",15
 MEMATTR $8000, $9fff, "+RWN"
	;[16] 
	SRCFILE "MiNTY.bas",16
	;[17]     OPTION EXPLICIT
	SRCFILE "MiNTY.bas",17
	;[18] 
	SRCFILE "MiNTY.bas",18
	;[19] 	' Include useful predefined constants
	SRCFILE "MiNTY.bas",19
	;[20] 	INCLUDE "constants.bas"
	SRCFILE "MiNTY.bas",20
	;FILE constants.bas
	;[1] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",1
	;[2] REM HEADER - CONSTANTS.BAS
	SRCFILE "constants.bas",2
	;[3] REM 
	SRCFILE "constants.bas",3
	;[4] REM Started by Mark Ball, July 2015
	SRCFILE "constants.bas",4
	;[5] REM
	SRCFILE "constants.bas",5
	;[6] REM Constants for use in IntyBASIC
	SRCFILE "constants.bas",6
	;[7] REM
	SRCFILE "constants.bas",7
	;[8] REM HISTORY
	SRCFILE "constants.bas",8
	;[9] REM -------
	SRCFILE "constants.bas",9
	;[10] REM 1.00F 05/07/15 - First version.
	SRCFILE "constants.bas",10
	;[11] REM 1.01F 07/07/15 - Added disc directions.
	SRCFILE "constants.bas",11
	;[12] REM                - Added background modes.
	SRCFILE "constants.bas",12
	;[13] REM                - Minor comment changes.
	SRCFILE "constants.bas",13
	;[14] REM 1.02F 08/07/15 - Renamed constants.
	SRCFILE "constants.bas",14
	;[15] REM                - Added background access information.
	SRCFILE "constants.bas",15
	;[16] REM                - Adjustments to layout.
	SRCFILE "constants.bas",16
	;[17] REM 1.03F 08/07/15 - Fixed comment delimiter.
	SRCFILE "constants.bas",17
	;[18] REM 1.04F 11/07/15 - Added useful functions.
	SRCFILE "constants.bas",18
	;[19] REM	               - Added controller movement mask.
	SRCFILE "constants.bas",19
	;[20] REM 1.05F 11/07/15 - Added BACKGROUND constants.
	SRCFILE "constants.bas",20
	;[21] REM 1.06F 11/07/15 - Changed Y, X order to X, Y in DEF FN functions.
	SRCFILE "constants.bas",21
	;[22] REM 1.07F 11/07/15 - Added colour stack advance.
	SRCFILE "constants.bas",22
	;[23] REM 1.08F 12/07/15 - Added functions for sprite position handling.
	SRCFILE "constants.bas",23
	;[24] REM 1.09F 12/07/15 - Added a function for resetting a sprite.
	SRCFILE "constants.bas",24
	;[25] REM 1.10F 13/07/15 - Added keypad constants.
	SRCFILE "constants.bas",25
	;[26] REM 1.11F 13/07/15 - Added side button constants.
	SRCFILE "constants.bas",26
	;[27] REM 1.12F 13/07/15 - Updated sprite functions.
	SRCFILE "constants.bas",27
	;[28] REM 1.13F 19/07/15 - Added border masking constants.
	SRCFILE "constants.bas",28
	;[29] REM 1.14F 20/07/15 - Added a combined border masking constant.
	SRCFILE "constants.bas",29
	;[30] REM 1.15F 20/07/15 - Renamed border masking constants to BORDER_HIDE_xxxx.
	SRCFILE "constants.bas",30
	;[31] REM 1.16F 28/09/15 - Fixed disc direction typos.
	SRCFILE "constants.bas",31
	;[32] REM 1.17F 30/09/15 - Fixed DISC_SOUTH_WEST value.
	SRCFILE "constants.bas",32
	;[33] REM 1.18F 05/12/15 - Fixed BG_XXXX colours.
	SRCFILE "constants.bas",33
	;[34] REM 1.19F 01/01/16 - Changed name of BACKTAB constant to avoid confusion with #BACKTAB array.
	SRCFILE "constants.bas",34
	;[35] REM                - Added pause key constants.
	SRCFILE "constants.bas",35
	;[36] REM 1.20F 14/01/16 - Added coloured squares mode's pixel colours.
	SRCFILE "constants.bas",36
	;[37] REM 1.21F 15/01/16 - Added coloured squares mode's X and Y limits.
	SRCFILE "constants.bas",37
	;[38] REM 1.22F 23/01/16 - Added PSG constants.
	SRCFILE "constants.bas",38
	;[39] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",39
	;[40] 
	SRCFILE "constants.bas",40
	;[41] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",41
	;[42] 
	SRCFILE "constants.bas",42
	;[43] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",43
	;[44] REM Background information.
	SRCFILE "constants.bas",44
	;[45] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",45
	;[46] CONST BACKTAB_ADDR			= $0200		' Start of the BACKground TABle (BACKTAB) in RAM.
	SRCFILE "constants.bas",46
const_BACKTAB_ADDR:	EQU 512
	;[47] CONST BACKGROUND_ROWS		= 12		' Height of the background in cards.
	SRCFILE "constants.bas",47
const_BACKGROUND_ROWS:	EQU 12
	;[48] CONST BACKGROUND_COLUMNS	= 20		' Width of the background in cards.
	SRCFILE "constants.bas",48
const_BACKGROUND_COLUMNS:	EQU 20
	;[49] 
	SRCFILE "constants.bas",49
	;[50] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",50
	;[51] REM Background GRAM cards.
	SRCFILE "constants.bas",51
	;[52] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",52
	;[53] CONST BG00 					= $0800
	SRCFILE "constants.bas",53
const_BG00:	EQU 2048
	;[54] CONST BG01 					= $0808
	SRCFILE "constants.bas",54
const_BG01:	EQU 2056
	;[55] CONST BG02 					= $0810
	SRCFILE "constants.bas",55
const_BG02:	EQU 2064
	;[56] CONST BG03 					= $0818
	SRCFILE "constants.bas",56
const_BG03:	EQU 2072
	;[57] CONST BG04 					= $0820
	SRCFILE "constants.bas",57
const_BG04:	EQU 2080
	;[58] CONST BG05 					= $0828
	SRCFILE "constants.bas",58
const_BG05:	EQU 2088
	;[59] CONST BG06 					= $0830
	SRCFILE "constants.bas",59
const_BG06:	EQU 2096
	;[60] CONST BG07 					= $0838
	SRCFILE "constants.bas",60
const_BG07:	EQU 2104
	;[61] CONST BG08 					= $0840
	SRCFILE "constants.bas",61
const_BG08:	EQU 2112
	;[62] CONST BG09 					= $0848
	SRCFILE "constants.bas",62
const_BG09:	EQU 2120
	;[63] CONST BG10 					= $0850
	SRCFILE "constants.bas",63
const_BG10:	EQU 2128
	;[64] CONST BG11 					= $0858
	SRCFILE "constants.bas",64
const_BG11:	EQU 2136
	;[65] CONST BG12 					= $0860
	SRCFILE "constants.bas",65
const_BG12:	EQU 2144
	;[66] CONST BG13 					= $0868
	SRCFILE "constants.bas",66
const_BG13:	EQU 2152
	;[67] CONST BG14 					= $0870
	SRCFILE "constants.bas",67
const_BG14:	EQU 2160
	;[68] CONST BG15 					= $0878
	SRCFILE "constants.bas",68
const_BG15:	EQU 2168
	;[69] CONST BG16 					= $0880
	SRCFILE "constants.bas",69
const_BG16:	EQU 2176
	;[70] CONST BG17 					= $0888
	SRCFILE "constants.bas",70
const_BG17:	EQU 2184
	;[71] CONST BG18 					= $0890
	SRCFILE "constants.bas",71
const_BG18:	EQU 2192
	;[72] CONST BG19 					= $0898
	SRCFILE "constants.bas",72
const_BG19:	EQU 2200
	;[73] CONST BG20 					= $08A0
	SRCFILE "constants.bas",73
const_BG20:	EQU 2208
	;[74] CONST BG21 					= $08A8
	SRCFILE "constants.bas",74
const_BG21:	EQU 2216
	;[75] CONST BG22 					= $08B0
	SRCFILE "constants.bas",75
const_BG22:	EQU 2224
	;[76] CONST BG23 					= $08B8
	SRCFILE "constants.bas",76
const_BG23:	EQU 2232
	;[77] CONST BG24 					= $08C0
	SRCFILE "constants.bas",77
const_BG24:	EQU 2240
	;[78] CONST BG25 					= $08C8
	SRCFILE "constants.bas",78
const_BG25:	EQU 2248
	;[79] CONST BG26 					= $08D0
	SRCFILE "constants.bas",79
const_BG26:	EQU 2256
	;[80] CONST BG27 					= $08D8
	SRCFILE "constants.bas",80
const_BG27:	EQU 2264
	;[81] CONST BG28 					= $08E0
	SRCFILE "constants.bas",81
const_BG28:	EQU 2272
	;[82] CONST BG29 					= $08E8
	SRCFILE "constants.bas",82
const_BG29:	EQU 2280
	;[83] CONST BG30 					= $08F0
	SRCFILE "constants.bas",83
const_BG30:	EQU 2288
	;[84] CONST BG31 					= $08F8
	SRCFILE "constants.bas",84
const_BG31:	EQU 2296
	;[85] CONST BG32 					= $0900
	SRCFILE "constants.bas",85
const_BG32:	EQU 2304
	;[86] CONST BG33 					= $0908
	SRCFILE "constants.bas",86
const_BG33:	EQU 2312
	;[87] CONST BG34 					= $0910
	SRCFILE "constants.bas",87
const_BG34:	EQU 2320
	;[88] CONST BG35 					= $0918
	SRCFILE "constants.bas",88
const_BG35:	EQU 2328
	;[89] CONST BG36 					= $0920
	SRCFILE "constants.bas",89
const_BG36:	EQU 2336
	;[90] CONST BG37 					= $0928
	SRCFILE "constants.bas",90
const_BG37:	EQU 2344
	;[91] CONST BG38 					= $0930
	SRCFILE "constants.bas",91
const_BG38:	EQU 2352
	;[92] CONST BG39 					= $0938
	SRCFILE "constants.bas",92
const_BG39:	EQU 2360
	;[93] CONST BG40 					= $0940
	SRCFILE "constants.bas",93
const_BG40:	EQU 2368
	;[94] CONST BG41 					= $0948
	SRCFILE "constants.bas",94
const_BG41:	EQU 2376
	;[95] CONST BG42 					= $0950
	SRCFILE "constants.bas",95
const_BG42:	EQU 2384
	;[96] CONST BG43 					= $0958
	SRCFILE "constants.bas",96
const_BG43:	EQU 2392
	;[97] CONST BG44 					= $0960
	SRCFILE "constants.bas",97
const_BG44:	EQU 2400
	;[98] CONST BG45 					= $0968
	SRCFILE "constants.bas",98
const_BG45:	EQU 2408
	;[99] CONST BG46 					= $0970
	SRCFILE "constants.bas",99
const_BG46:	EQU 2416
	;[100] CONST BG47 					= $0978
	SRCFILE "constants.bas",100
const_BG47:	EQU 2424
	;[101] CONST BG48 					= $0980
	SRCFILE "constants.bas",101
const_BG48:	EQU 2432
	;[102] CONST BG49 					= $0988
	SRCFILE "constants.bas",102
const_BG49:	EQU 2440
	;[103] CONST BG50 					= $0990
	SRCFILE "constants.bas",103
const_BG50:	EQU 2448
	;[104] CONST BG51 					= $0998
	SRCFILE "constants.bas",104
const_BG51:	EQU 2456
	;[105] CONST BG52 					= $09A0
	SRCFILE "constants.bas",105
const_BG52:	EQU 2464
	;[106] CONST BG53 					= $09A8
	SRCFILE "constants.bas",106
const_BG53:	EQU 2472
	;[107] CONST BG54 					= $09B0
	SRCFILE "constants.bas",107
const_BG54:	EQU 2480
	;[108] CONST BG55 					= $09B8
	SRCFILE "constants.bas",108
const_BG55:	EQU 2488
	;[109] CONST BG56 					= $09C0
	SRCFILE "constants.bas",109
const_BG56:	EQU 2496
	;[110] CONST BG57 					= $09C8
	SRCFILE "constants.bas",110
const_BG57:	EQU 2504
	;[111] CONST BG58 					= $09D0
	SRCFILE "constants.bas",111
const_BG58:	EQU 2512
	;[112] CONST BG59 					= $09D8
	SRCFILE "constants.bas",112
const_BG59:	EQU 2520
	;[113] CONST BG60 					= $09E0
	SRCFILE "constants.bas",113
const_BG60:	EQU 2528
	;[114] CONST BG61 					= $09E8
	SRCFILE "constants.bas",114
const_BG61:	EQU 2536
	;[115] CONST BG62 					= $09F0
	SRCFILE "constants.bas",115
const_BG62:	EQU 2544
	;[116] CONST BG63 					= $09F8
	SRCFILE "constants.bas",116
const_BG63:	EQU 2552
	;[117] 	
	SRCFILE "constants.bas",117
	;[118] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",118
	;[119] 
	SRCFILE "constants.bas",119
	;[120] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",120
	;[121] REM GRAM card index numbers.
	SRCFILE "constants.bas",121
	;[122] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",122
	;[123] REM Note: For use with the "define" command.
	SRCFILE "constants.bas",123
	;[124] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",124
	;[125] CONST DEF00 				= $0000
	SRCFILE "constants.bas",125
const_DEF00:	EQU 0
	;[126] CONST DEF01 				= $0001
	SRCFILE "constants.bas",126
const_DEF01:	EQU 1
	;[127] CONST DEF02 				= $0002
	SRCFILE "constants.bas",127
const_DEF02:	EQU 2
	;[128] CONST DEF03 				= $0003
	SRCFILE "constants.bas",128
const_DEF03:	EQU 3
	;[129] CONST DEF04 				= $0004
	SRCFILE "constants.bas",129
const_DEF04:	EQU 4
	;[130] CONST DEF05 				= $0005
	SRCFILE "constants.bas",130
const_DEF05:	EQU 5
	;[131] CONST DEF06 				= $0006
	SRCFILE "constants.bas",131
const_DEF06:	EQU 6
	;[132] CONST DEF07 				= $0007
	SRCFILE "constants.bas",132
const_DEF07:	EQU 7
	;[133] CONST DEF08 				= $0008
	SRCFILE "constants.bas",133
const_DEF08:	EQU 8
	;[134] CONST DEF09 				= $0009
	SRCFILE "constants.bas",134
const_DEF09:	EQU 9
	;[135] CONST DEF10 				= $000A
	SRCFILE "constants.bas",135
const_DEF10:	EQU 10
	;[136] CONST DEF11 				= $000B
	SRCFILE "constants.bas",136
const_DEF11:	EQU 11
	;[137] CONST DEF12 				= $000C
	SRCFILE "constants.bas",137
const_DEF12:	EQU 12
	;[138] CONST DEF13 				= $000D
	SRCFILE "constants.bas",138
const_DEF13:	EQU 13
	;[139] CONST DEF14 				= $000E
	SRCFILE "constants.bas",139
const_DEF14:	EQU 14
	;[140] CONST DEF15 				= $000F
	SRCFILE "constants.bas",140
const_DEF15:	EQU 15
	;[141] CONST DEF16 				= $0010
	SRCFILE "constants.bas",141
const_DEF16:	EQU 16
	;[142] CONST DEF17 				= $0011
	SRCFILE "constants.bas",142
const_DEF17:	EQU 17
	;[143] CONST DEF18 				= $0012
	SRCFILE "constants.bas",143
const_DEF18:	EQU 18
	;[144] CONST DEF19 				= $0013
	SRCFILE "constants.bas",144
const_DEF19:	EQU 19
	;[145] CONST DEF20 				= $0014
	SRCFILE "constants.bas",145
const_DEF20:	EQU 20
	;[146] CONST DEF21 				= $0015
	SRCFILE "constants.bas",146
const_DEF21:	EQU 21
	;[147] CONST DEF22 				= $0016
	SRCFILE "constants.bas",147
const_DEF22:	EQU 22
	;[148] CONST DEF23 				= $0017
	SRCFILE "constants.bas",148
const_DEF23:	EQU 23
	;[149] CONST DEF24 				= $0018
	SRCFILE "constants.bas",149
const_DEF24:	EQU 24
	;[150] CONST DEF25 				= $0019
	SRCFILE "constants.bas",150
const_DEF25:	EQU 25
	;[151] CONST DEF26 				= $001A
	SRCFILE "constants.bas",151
const_DEF26:	EQU 26
	;[152] CONST DEF27 				= $001B
	SRCFILE "constants.bas",152
const_DEF27:	EQU 27
	;[153] CONST DEF28 				= $001C
	SRCFILE "constants.bas",153
const_DEF28:	EQU 28
	;[154] CONST DEF29 				= $001D
	SRCFILE "constants.bas",154
const_DEF29:	EQU 29
	;[155] CONST DEF30 				= $001E
	SRCFILE "constants.bas",155
const_DEF30:	EQU 30
	;[156] CONST DEF31 				= $001F
	SRCFILE "constants.bas",156
const_DEF31:	EQU 31
	;[157] CONST DEF32 				= $0020
	SRCFILE "constants.bas",157
const_DEF32:	EQU 32
	;[158] CONST DEF33 				= $0021
	SRCFILE "constants.bas",158
const_DEF33:	EQU 33
	;[159] CONST DEF34 				= $0022
	SRCFILE "constants.bas",159
const_DEF34:	EQU 34
	;[160] CONST DEF35 				= $0023
	SRCFILE "constants.bas",160
const_DEF35:	EQU 35
	;[161] CONST DEF36 				= $0024
	SRCFILE "constants.bas",161
const_DEF36:	EQU 36
	;[162] CONST DEF37 				= $0025
	SRCFILE "constants.bas",162
const_DEF37:	EQU 37
	;[163] CONST DEF38 				= $0026
	SRCFILE "constants.bas",163
const_DEF38:	EQU 38
	;[164] CONST DEF39 				= $0027
	SRCFILE "constants.bas",164
const_DEF39:	EQU 39
	;[165] CONST DEF40 				= $0028
	SRCFILE "constants.bas",165
const_DEF40:	EQU 40
	;[166] CONST DEF41 				= $0029
	SRCFILE "constants.bas",166
const_DEF41:	EQU 41
	;[167] CONST DEF42 				= $002A
	SRCFILE "constants.bas",167
const_DEF42:	EQU 42
	;[168] CONST DEF43 				= $002B
	SRCFILE "constants.bas",168
const_DEF43:	EQU 43
	;[169] CONST DEF44 				= $002C
	SRCFILE "constants.bas",169
const_DEF44:	EQU 44
	;[170] CONST DEF45 				= $002D
	SRCFILE "constants.bas",170
const_DEF45:	EQU 45
	;[171] CONST DEF46 				= $002E
	SRCFILE "constants.bas",171
const_DEF46:	EQU 46
	;[172] CONST DEF47 				= $002F
	SRCFILE "constants.bas",172
const_DEF47:	EQU 47
	;[173] CONST DEF48 				= $0030
	SRCFILE "constants.bas",173
const_DEF48:	EQU 48
	;[174] CONST DEF49 				= $0031
	SRCFILE "constants.bas",174
const_DEF49:	EQU 49
	;[175] CONST DEF50 				= $0032
	SRCFILE "constants.bas",175
const_DEF50:	EQU 50
	;[176] CONST DEF51 				= $0033
	SRCFILE "constants.bas",176
const_DEF51:	EQU 51
	;[177] CONST DEF52 				= $0034
	SRCFILE "constants.bas",177
const_DEF52:	EQU 52
	;[178] CONST DEF53 				= $0035
	SRCFILE "constants.bas",178
const_DEF53:	EQU 53
	;[179] CONST DEF54 				= $0036
	SRCFILE "constants.bas",179
const_DEF54:	EQU 54
	;[180] CONST DEF55 				= $0037
	SRCFILE "constants.bas",180
const_DEF55:	EQU 55
	;[181] CONST DEF56 				= $0038
	SRCFILE "constants.bas",181
const_DEF56:	EQU 56
	;[182] CONST DEF57 				= $0039
	SRCFILE "constants.bas",182
const_DEF57:	EQU 57
	;[183] CONST DEF58 				= $003A
	SRCFILE "constants.bas",183
const_DEF58:	EQU 58
	;[184] CONST DEF59 				= $003B
	SRCFILE "constants.bas",184
const_DEF59:	EQU 59
	;[185] CONST DEF60 				= $003C
	SRCFILE "constants.bas",185
const_DEF60:	EQU 60
	;[186] CONST DEF61 				= $003D
	SRCFILE "constants.bas",186
const_DEF61:	EQU 61
	;[187] CONST DEF62 				= $003E
	SRCFILE "constants.bas",187
const_DEF62:	EQU 62
	;[188] CONST DEF63 				= $003F
	SRCFILE "constants.bas",188
const_DEF63:	EQU 63
	;[189] 
	SRCFILE "constants.bas",189
	;[190] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",190
	;[191] 
	SRCFILE "constants.bas",191
	;[192] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",192
	;[193] REM Screen modes.
	SRCFILE "constants.bas",193
	;[194] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",194
	;[195] REM Note: For use with the "mode" command.
	SRCFILE "constants.bas",195
	;[196] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",196
	;[197] CONST SCREEN_COLOR_STACK			= $0000
	SRCFILE "constants.bas",197
const_SCREEN_COLOR_STACK:	EQU 0
	;[198] CONST SCREEN_FOREGROUND_BACKGROUND	= $0001
	SRCFILE "constants.bas",198
const_SCREEN_FOREGROUND_BACKGROUND:	EQU 1
	;[199] REM Abbreviated versions.
	SRCFILE "constants.bas",199
	;[200] CONST SCREEN_CS						= $0000
	SRCFILE "constants.bas",200
const_SCREEN_CS:	EQU 0
	;[201] CONST SCREEN_FB						= $0001
	SRCFILE "constants.bas",201
const_SCREEN_FB:	EQU 1
	;[202] 
	SRCFILE "constants.bas",202
	;[203] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",203
	;[204] 
	SRCFILE "constants.bas",204
	;[205] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",205
	;[206] REM COLORS - Border.
	SRCFILE "constants.bas",206
	;[207] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",207
	;[208] REM Notes:
	SRCFILE "constants.bas",208
	;[209] REM - For use with the commands "mode 0" and "mode 1".
	SRCFILE "constants.bas",209
	;[210] REM - For use with the "border" command.
	SRCFILE "constants.bas",210
	;[211] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",211
	;[212] CONST BORDER_BLACK			= $0000
	SRCFILE "constants.bas",212
const_BORDER_BLACK:	EQU 0
	;[213] CONST BORDER_BLUE			= $0001
	SRCFILE "constants.bas",213
const_BORDER_BLUE:	EQU 1
	;[214] CONST BORDER_RED			= $0002
	SRCFILE "constants.bas",214
const_BORDER_RED:	EQU 2
	;[215] CONST BORDER_TAN			= $0003
	SRCFILE "constants.bas",215
const_BORDER_TAN:	EQU 3
	;[216] CONST BORDER_DARKGREEN		= $0004
	SRCFILE "constants.bas",216
const_BORDER_DARKGREEN:	EQU 4
	;[217] CONST BORDER_GREEN			= $0005
	SRCFILE "constants.bas",217
const_BORDER_GREEN:	EQU 5
	;[218] CONST BORDER_YELLOW			= $0006
	SRCFILE "constants.bas",218
const_BORDER_YELLOW:	EQU 6
	;[219] CONST BORDER_WHITE			= $0007
	SRCFILE "constants.bas",219
const_BORDER_WHITE:	EQU 7
	;[220] CONST BORDER_GREY			= $0008
	SRCFILE "constants.bas",220
const_BORDER_GREY:	EQU 8
	;[221] CONST BORDER_CYAN			= $0009
	SRCFILE "constants.bas",221
const_BORDER_CYAN:	EQU 9
	;[222] CONST BORDER_ORANGE			= $000A
	SRCFILE "constants.bas",222
const_BORDER_ORANGE:	EQU 10
	;[223] CONST BORDER_BROWN			= $000B
	SRCFILE "constants.bas",223
const_BORDER_BROWN:	EQU 11
	;[224] CONST BORDER_PINK			= $000C
	SRCFILE "constants.bas",224
const_BORDER_PINK:	EQU 12
	;[225] CONST BORDER_LIGHTBLUE		= $000D
	SRCFILE "constants.bas",225
const_BORDER_LIGHTBLUE:	EQU 13
	;[226] CONST BORDER_YELLOWGREEN	= $000E
	SRCFILE "constants.bas",226
const_BORDER_YELLOWGREEN:	EQU 14
	;[227] CONST BORDER_PURPLE			= $000F
	SRCFILE "constants.bas",227
const_BORDER_PURPLE:	EQU 15
	;[228] 
	SRCFILE "constants.bas",228
	;[229] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",229
	;[230] 
	SRCFILE "constants.bas",230
	;[231] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",231
	;[232] REM BORDER - Edge masks.
	SRCFILE "constants.bas",232
	;[233] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",233
	;[234] REM Note: For use with the "border color, edge" command.
	SRCFILE "constants.bas",234
	;[235] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",235
	;[236] CONST BORDER_HIDE_LEFT_EDGE		= $0001		' Hide the leftmost column of the background.
	SRCFILE "constants.bas",236
const_BORDER_HIDE_LEFT_EDGE:	EQU 1
	;[237] CONST BORDER_HIDE_TOP_EDGE		= $0002		' Hide the topmost row of the background.
	SRCFILE "constants.bas",237
const_BORDER_HIDE_TOP_EDGE:	EQU 2
	;[238] CONST BORDER_HIDE_TOP_LEFT_EDGE	= $0003		' Hide both the topmost row and leftmost column of the background.
	SRCFILE "constants.bas",238
const_BORDER_HIDE_TOP_LEFT_EDGE:	EQU 3
	;[239] 
	SRCFILE "constants.bas",239
	;[240] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",240
	;[241] 
	SRCFILE "constants.bas",241
	;[242] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",242
	;[243] REM COLORS - Mode 0 (Color Stack).
	SRCFILE "constants.bas",243
	;[244] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",244
	;[245] REM Stack
	SRCFILE "constants.bas",245
	;[246] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",246
	;[247] REM Note: For use as the last 4 parameters used in the "mode 1" command.
	SRCFILE "constants.bas",247
	;[248] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",248
	;[249] CONST STACK_BLACK			= $0000
	SRCFILE "constants.bas",249
const_STACK_BLACK:	EQU 0
	;[250] CONST STACK_BLUE			= $0001
	SRCFILE "constants.bas",250
const_STACK_BLUE:	EQU 1
	;[251] CONST STACK_RED				= $0002
	SRCFILE "constants.bas",251
const_STACK_RED:	EQU 2
	;[252] CONST STACK_TAN				= $0003
	SRCFILE "constants.bas",252
const_STACK_TAN:	EQU 3
	;[253] CONST STACK_DARKGREEN		= $0004
	SRCFILE "constants.bas",253
const_STACK_DARKGREEN:	EQU 4
	;[254] CONST STACK_GREEN			= $0005
	SRCFILE "constants.bas",254
const_STACK_GREEN:	EQU 5
	;[255] CONST STACK_YELLOW			= $0006
	SRCFILE "constants.bas",255
const_STACK_YELLOW:	EQU 6
	;[256] CONST STACK_WHITE			= $0007
	SRCFILE "constants.bas",256
const_STACK_WHITE:	EQU 7
	;[257] CONST STACK_GREY			= $0008
	SRCFILE "constants.bas",257
const_STACK_GREY:	EQU 8
	;[258] CONST STACK_CYAN			= $0009
	SRCFILE "constants.bas",258
const_STACK_CYAN:	EQU 9
	;[259] CONST STACK_ORANGE			= $000A
	SRCFILE "constants.bas",259
const_STACK_ORANGE:	EQU 10
	;[260] CONST STACK_BROWN			= $000B
	SRCFILE "constants.bas",260
const_STACK_BROWN:	EQU 11
	;[261] CONST STACK_PINK			= $000C
	SRCFILE "constants.bas",261
const_STACK_PINK:	EQU 12
	;[262] CONST STACK_LIGHTBLUE		= $000D
	SRCFILE "constants.bas",262
const_STACK_LIGHTBLUE:	EQU 13
	;[263] CONST STACK_YELLOWGREEN		= $000E
	SRCFILE "constants.bas",263
const_STACK_YELLOWGREEN:	EQU 14
	;[264] CONST STACK_PURPLE			= $000F
	SRCFILE "constants.bas",264
const_STACK_PURPLE:	EQU 15
	;[265] 
	SRCFILE "constants.bas",265
	;[266] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",266
	;[267] REM Foreground.
	SRCFILE "constants.bas",267
	;[268] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",268
	;[269] REM Notes:
	SRCFILE "constants.bas",269
	;[270] REM - For use with "peek/poke" commands that access BACKTAB.
	SRCFILE "constants.bas",270
	;[271] REM - Only one foreground colour permitted per background card.
	SRCFILE "constants.bas",271
	;[272] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",272
	;[273] CONST CS_BLACK				= $0000
	SRCFILE "constants.bas",273
const_CS_BLACK:	EQU 0
	;[274] CONST CS_BLUE				= $0001
	SRCFILE "constants.bas",274
const_CS_BLUE:	EQU 1
	;[275] CONST CS_RED				= $0002
	SRCFILE "constants.bas",275
const_CS_RED:	EQU 2
	;[276] CONST CS_TAN				= $0003
	SRCFILE "constants.bas",276
const_CS_TAN:	EQU 3
	;[277] CONST CS_DARKGREEN			= $0004
	SRCFILE "constants.bas",277
const_CS_DARKGREEN:	EQU 4
	;[278] CONST CS_GREEN				= $0005
	SRCFILE "constants.bas",278
const_CS_GREEN:	EQU 5
	;[279] CONST CS_YELLOW				= $0006
	SRCFILE "constants.bas",279
const_CS_YELLOW:	EQU 6
	;[280] CONST CS_WHITE				= $0007
	SRCFILE "constants.bas",280
const_CS_WHITE:	EQU 7
	;[281] CONST CS_GREY				= $1000
	SRCFILE "constants.bas",281
const_CS_GREY:	EQU 4096
	;[282] CONST CS_CYAN				= $1001
	SRCFILE "constants.bas",282
const_CS_CYAN:	EQU 4097
	;[283] CONST CS_ORANGE				= $1002
	SRCFILE "constants.bas",283
const_CS_ORANGE:	EQU 4098
	;[284] CONST CS_BROWN				= $1003
	SRCFILE "constants.bas",284
const_CS_BROWN:	EQU 4099
	;[285] CONST CS_PINK				= $1004
	SRCFILE "constants.bas",285
const_CS_PINK:	EQU 4100
	;[286] CONST CS_LIGHTBLUE			= $1005
	SRCFILE "constants.bas",286
const_CS_LIGHTBLUE:	EQU 4101
	;[287] CONST CS_YELLOWGREEN		= $1006
	SRCFILE "constants.bas",287
const_CS_YELLOWGREEN:	EQU 4102
	;[288] CONST CS_PURPLE				= $1007
	SRCFILE "constants.bas",288
const_CS_PURPLE:	EQU 4103
	;[289] 
	SRCFILE "constants.bas",289
	;[290] CONST CS_CARD_DATA_MASK		= $07F8		' Mask to get the background card's data.
	SRCFILE "constants.bas",290
const_CS_CARD_DATA_MASK:	EQU 2040
	;[291] 
	SRCFILE "constants.bas",291
	;[292] CONST CS_ADVANCE			= $2000		' Advance the colour stack by one position.
	SRCFILE "constants.bas",292
const_CS_ADVANCE:	EQU 8192
	;[293] 
	SRCFILE "constants.bas",293
	;[294] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",294
	;[295] REM Coloured squares mode.
	SRCFILE "constants.bas",295
	;[296] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",296
	;[297] REM Notes :
	SRCFILE "constants.bas",297
	;[298] REM - Only available in colour stack mode.
	SRCFILE "constants.bas",298
	;[299] REM - Pixels in each BACKTAB card are arranged in the following manner:
	SRCFILE "constants.bas",299
	;[300] REM +-------+-------+
	SRCFILE "constants.bas",300
	;[301] REM | Pixel | Pixel |
	SRCFILE "constants.bas",301
	;[302] REM |   0   |   1   !
	SRCFILE "constants.bas",302
	;[303] REM +-------+-------+
	SRCFILE "constants.bas",303
	;[304] REM | Pixel | Pixel |
	SRCFILE "constants.bas",304
	;[305] REM |   2   |   3   !
	SRCFILE "constants.bas",305
	;[306] REM +-------+-------+
	SRCFILE "constants.bas",306
	;[307] REM
	SRCFILE "constants.bas",307
	;[308] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",308
	;[309] CONST CS_COLOUR_SQUARES_ENABLE	=$1000
	SRCFILE "constants.bas",309
const_CS_COLOUR_SQUARES_ENABLE:	EQU 4096
	;[310] CONST CS_PIX0_BLACK				=0
	SRCFILE "constants.bas",310
const_CS_PIX0_BLACK:	EQU 0
	;[311] CONST CS_PIX0_BLUE				=1
	SRCFILE "constants.bas",311
const_CS_PIX0_BLUE:	EQU 1
	;[312] CONST CS_PIX0_RED				=2
	SRCFILE "constants.bas",312
const_CS_PIX0_RED:	EQU 2
	;[313] CONST CS_PIX0_TAN				=3
	SRCFILE "constants.bas",313
const_CS_PIX0_TAN:	EQU 3
	;[314] CONST CS_PIX0_DARKGREEN			=4
	SRCFILE "constants.bas",314
const_CS_PIX0_DARKGREEN:	EQU 4
	;[315] CONST CS_PIX0_GREEN				=5
	SRCFILE "constants.bas",315
const_CS_PIX0_GREEN:	EQU 5
	;[316] CONST CS_PIX0_YELLOW			=6
	SRCFILE "constants.bas",316
const_CS_PIX0_YELLOW:	EQU 6
	;[317] CONST CS_PIX0_BACKGROUND		=7
	SRCFILE "constants.bas",317
const_CS_PIX0_BACKGROUND:	EQU 7
	;[318] CONST CS_PIX1_BLACK				=0
	SRCFILE "constants.bas",318
const_CS_PIX1_BLACK:	EQU 0
	;[319] CONST CS_PIX1_BLUE				=1*8
	SRCFILE "constants.bas",319
const_CS_PIX1_BLUE:	EQU 8
	;[320] CONST CS_PIX1_RED				=2*8
	SRCFILE "constants.bas",320
const_CS_PIX1_RED:	EQU 16
	;[321] CONST CS_PIX1_TAN				=3*8
	SRCFILE "constants.bas",321
const_CS_PIX1_TAN:	EQU 24
	;[322] CONST CS_PIX1_DARKGREEN			=4*8
	SRCFILE "constants.bas",322
const_CS_PIX1_DARKGREEN:	EQU 32
	;[323] CONST CS_PIX1_GREEN				=5*8
	SRCFILE "constants.bas",323
const_CS_PIX1_GREEN:	EQU 40
	;[324] CONST CS_PIX1_YELLOW			=6*8
	SRCFILE "constants.bas",324
const_CS_PIX1_YELLOW:	EQU 48
	;[325] CONST CS_PIX1_BACKGROUND		=7*8
	SRCFILE "constants.bas",325
const_CS_PIX1_BACKGROUND:	EQU 56
	;[326] CONST CS_PIX2_BLACK				=0
	SRCFILE "constants.bas",326
const_CS_PIX2_BLACK:	EQU 0
	;[327] CONST CS_PIX2_BLUE				=1*64
	SRCFILE "constants.bas",327
const_CS_PIX2_BLUE:	EQU 64
	;[328] CONST CS_PIX2_RED				=2*64
	SRCFILE "constants.bas",328
const_CS_PIX2_RED:	EQU 128
	;[329] CONST CS_PIX2_TAN				=3*64
	SRCFILE "constants.bas",329
const_CS_PIX2_TAN:	EQU 192
	;[330] CONST CS_PIX2_DARKGREEN			=4*64
	SRCFILE "constants.bas",330
const_CS_PIX2_DARKGREEN:	EQU 256
	;[331] CONST CS_PIX2_GREEN				=5*64
	SRCFILE "constants.bas",331
const_CS_PIX2_GREEN:	EQU 320
	;[332] CONST CS_PIX2_YELLOW			=6*64
	SRCFILE "constants.bas",332
const_CS_PIX2_YELLOW:	EQU 384
	;[333] CONST CS_PIX2_BACKGROUND		=7*64
	SRCFILE "constants.bas",333
const_CS_PIX2_BACKGROUND:	EQU 448
	;[334] CONST CS_PIX3_BLACK				=0
	SRCFILE "constants.bas",334
const_CS_PIX3_BLACK:	EQU 0
	;[335] CONST CS_PIX3_BLUE				=$0200
	SRCFILE "constants.bas",335
const_CS_PIX3_BLUE:	EQU 512
	;[336] CONST CS_PIX3_RED				=$0400
	SRCFILE "constants.bas",336
const_CS_PIX3_RED:	EQU 1024
	;[337] CONST CS_PIX3_TAN				=$0600
	SRCFILE "constants.bas",337
const_CS_PIX3_TAN:	EQU 1536
	;[338] CONST CS_PIX3_DARKGREEN			=$2000
	SRCFILE "constants.bas",338
const_CS_PIX3_DARKGREEN:	EQU 8192
	;[339] CONST CS_PIX3_GREEN				=$2200
	SRCFILE "constants.bas",339
const_CS_PIX3_GREEN:	EQU 8704
	;[340] CONST CS_PIX3_YELLOW			=$2400
	SRCFILE "constants.bas",340
const_CS_PIX3_YELLOW:	EQU 9216
	;[341] CONST CS_PIX3_BACKGROUND		=$2600
	SRCFILE "constants.bas",341
const_CS_PIX3_BACKGROUND:	EQU 9728
	;[342] CONST CS_PIX_MASK				=CS_COLOUR_SQUARES_ENABLE+CS_PIX0_BACKGROUND+CS_PIX1_BACKGROUND+CS_PIX2_BACKGROUND+CS_PIX3_BACKGROUND
	SRCFILE "constants.bas",342
const_CS_PIX_MASK:	EQU 14335
	;[343] 
	SRCFILE "constants.bas",343
	;[344] CONST CS_PIX_X_MIN				=0		' Minimum x coordinate.
	SRCFILE "constants.bas",344
const_CS_PIX_X_MIN:	EQU 0
	;[345] CONST CS_PIX_X_MAX				=39		' Maximum x coordinate.
	SRCFILE "constants.bas",345
const_CS_PIX_X_MAX:	EQU 39
	;[346] CONST CS_PIX_Y_MIN				=0		' Minimum Y coordinate.
	SRCFILE "constants.bas",346
const_CS_PIX_Y_MIN:	EQU 0
	;[347] CONST CS_PIX_Y_MAX				=23		' Maximum Y coordinate.
	SRCFILE "constants.bas",347
const_CS_PIX_Y_MAX:	EQU 23
	;[348] 
	SRCFILE "constants.bas",348
	;[349] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",349
	;[350] 
	SRCFILE "constants.bas",350
	;[351] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",351
	;[352] REM COLORS - Mode 1 (Foreground Background)
	SRCFILE "constants.bas",352
	;[353] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",353
	;[354] REM Foreground.
	SRCFILE "constants.bas",354
	;[355] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",355
	;[356] REM Notes:
	SRCFILE "constants.bas",356
	;[357] REM - For use with "peek/poke" commands that access BACKTAB.
	SRCFILE "constants.bas",357
	;[358] REM - Only one foreground colour permitted per background card.
	SRCFILE "constants.bas",358
	;[359] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",359
	;[360] CONST FG_BLACK				= $0000
	SRCFILE "constants.bas",360
const_FG_BLACK:	EQU 0
	;[361] CONST FG_BLUE				= $0001
	SRCFILE "constants.bas",361
const_FG_BLUE:	EQU 1
	;[362] CONST FG_RED				= $0002
	SRCFILE "constants.bas",362
const_FG_RED:	EQU 2
	;[363] CONST FG_TAN				= $0003
	SRCFILE "constants.bas",363
const_FG_TAN:	EQU 3
	;[364] CONST FG_DARKGREEN			= $0004
	SRCFILE "constants.bas",364
const_FG_DARKGREEN:	EQU 4
	;[365] CONST FG_GREEN				= $0005
	SRCFILE "constants.bas",365
const_FG_GREEN:	EQU 5
	;[366] CONST FG_YELLOW				= $0006
	SRCFILE "constants.bas",366
const_FG_YELLOW:	EQU 6
	;[367] CONST FG_WHITE				= $0007
	SRCFILE "constants.bas",367
const_FG_WHITE:	EQU 7
	;[368] 
	SRCFILE "constants.bas",368
	;[369] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",369
	;[370] REM Background.
	SRCFILE "constants.bas",370
	;[371] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",371
	;[372] REM Notes:
	SRCFILE "constants.bas",372
	;[373] REM - For use with "peek/poke" commands that access BACKTAB.
	SRCFILE "constants.bas",373
	;[374] REM - Only one background colour permitted per background card.
	SRCFILE "constants.bas",374
	;[375] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",375
	;[376] CONST BG_BLACK				= $0000
	SRCFILE "constants.bas",376
const_BG_BLACK:	EQU 0
	;[377] CONST BG_BLUE				= $0200
	SRCFILE "constants.bas",377
const_BG_BLUE:	EQU 512
	;[378] CONST BG_RED				= $0400
	SRCFILE "constants.bas",378
const_BG_RED:	EQU 1024
	;[379] CONST BG_TAN				= $0600
	SRCFILE "constants.bas",379
const_BG_TAN:	EQU 1536
	;[380] CONST BG_DARKGREEN			= $2000
	SRCFILE "constants.bas",380
const_BG_DARKGREEN:	EQU 8192
	;[381] CONST BG_GREEN				= $2200
	SRCFILE "constants.bas",381
const_BG_GREEN:	EQU 8704
	;[382] CONST BG_YELLOW				= $2400
	SRCFILE "constants.bas",382
const_BG_YELLOW:	EQU 9216
	;[383] CONST BG_WHITE				= $2600
	SRCFILE "constants.bas",383
const_BG_WHITE:	EQU 9728
	;[384] CONST BG_GREY				= $1000
	SRCFILE "constants.bas",384
const_BG_GREY:	EQU 4096
	;[385] CONST BG_CYAN				= $1200
	SRCFILE "constants.bas",385
const_BG_CYAN:	EQU 4608
	;[386] CONST BG_ORANGE				= $1400
	SRCFILE "constants.bas",386
const_BG_ORANGE:	EQU 5120
	;[387] CONST BG_BROWN				= $1600
	SRCFILE "constants.bas",387
const_BG_BROWN:	EQU 5632
	;[388] CONST BG_PINK				= $3000
	SRCFILE "constants.bas",388
const_BG_PINK:	EQU 12288
	;[389] CONST BG_LIGHTBLUE			= $3200
	SRCFILE "constants.bas",389
const_BG_LIGHTBLUE:	EQU 12800
	;[390] CONST BG_YELLOWGREEN		= $3400
	SRCFILE "constants.bas",390
const_BG_YELLOWGREEN:	EQU 13312
	;[391] CONST BG_PURPLE				= $3600
	SRCFILE "constants.bas",391
const_BG_PURPLE:	EQU 13824
	;[392] 
	SRCFILE "constants.bas",392
	;[393] CONST FGBG_CARD_DATA_MASK	= $01F8		' Mask to get the background card's data.
	SRCFILE "constants.bas",393
const_FGBG_CARD_DATA_MASK:	EQU 504
	;[394] 
	SRCFILE "constants.bas",394
	;[395] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",395
	;[396] 
	SRCFILE "constants.bas",396
	;[397] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",397
	;[398] REM Sprites.
	SRCFILE "constants.bas",398
	;[399] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",399
	;[400] REM Note: For use with "sprite" command.
	SRCFILE "constants.bas",400
	;[401] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",401
	;[402] REM X
	SRCFILE "constants.bas",402
	;[403] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",403
	;[404] REM Note: Add these constants to the sprite command's X parameter.
	SRCFILE "constants.bas",404
	;[405] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",405
	;[406] CONST HIT					= $0100		' Enable the sprite's collision detection.
	SRCFILE "constants.bas",406
const_HIT:	EQU 256
	;[407] CONST VISIBLE				= $0200		' Make the sprite visible.
	SRCFILE "constants.bas",407
const_VISIBLE:	EQU 512
	;[408] CONST ZOOMX2				= $0400		' Make the sprite twice the width.
	SRCFILE "constants.bas",408
const_ZOOMX2:	EQU 1024
	;[409] 
	SRCFILE "constants.bas",409
	;[410] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",410
	;[411] REM Y
	SRCFILE "constants.bas",411
	;[412] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",412
	;[413] REM Note: Add these constants to the sprite command's Y parameter.
	SRCFILE "constants.bas",413
	;[414] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",414
	;[415] CONST DOUBLEY				= $0080		' Make a double height sprite (with 2 GRAM cards).
	SRCFILE "constants.bas",415
const_DOUBLEY:	EQU 128
	;[416] CONST ZOOMY2				= $0100		' Make the sprite twice (x2) the normal height.
	SRCFILE "constants.bas",416
const_ZOOMY2:	EQU 256
	;[417] CONST ZOOMY4				= $0200		' Make the sprite quadruple (x4) the normal height.
	SRCFILE "constants.bas",417
const_ZOOMY4:	EQU 512
	;[418] CONST ZOOMY8				= $0300		' Make the sprite octuple (x8) the normal height.
	SRCFILE "constants.bas",418
const_ZOOMY8:	EQU 768
	;[419] CONST FLIPX					= $0400		' Flip/mirror the sprite in X.
	SRCFILE "constants.bas",419
const_FLIPX:	EQU 1024
	;[420] CONST FLIPY					= $0800		' Flip/mirror the sprite in Y.
	SRCFILE "constants.bas",420
const_FLIPY:	EQU 2048
	;[421] CONST MIRROR				= $0C00		' Flip/mirror the sprite in both X and Y.
	SRCFILE "constants.bas",421
const_MIRROR:	EQU 3072
	;[422] 
	SRCFILE "constants.bas",422
	;[423] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",423
	;[424] REM A
	SRCFILE "constants.bas",424
	;[425] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",425
	;[426] REM Notes:
	SRCFILE "constants.bas",426
	;[427] REM - Combine to create the sprite command's A parameter.
	SRCFILE "constants.bas",427
	;[428] REM - Only one colour per sprite.
	SRCFILE "constants.bas",428
	;[429] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",429
	;[430] CONST GRAM					= $0800		' Sprite's data is located in GRAM.
	SRCFILE "constants.bas",430
const_GRAM:	EQU 2048
	;[431] CONST BEHIND				= $2000		' Sprite is behind the background.
	SRCFILE "constants.bas",431
const_BEHIND:	EQU 8192
	;[432] CONST SPR_BLACK				= $0000
	SRCFILE "constants.bas",432
const_SPR_BLACK:	EQU 0
	;[433] CONST SPR_BLUE				= $0001
	SRCFILE "constants.bas",433
const_SPR_BLUE:	EQU 1
	;[434] CONST SPR_RED				= $0002
	SRCFILE "constants.bas",434
const_SPR_RED:	EQU 2
	;[435] CONST SPR_TAN				= $0003
	SRCFILE "constants.bas",435
const_SPR_TAN:	EQU 3
	;[436] CONST SPR_DARKGREEN			= $0004
	SRCFILE "constants.bas",436
const_SPR_DARKGREEN:	EQU 4
	;[437] CONST SPR_GREEN				= $0005
	SRCFILE "constants.bas",437
const_SPR_GREEN:	EQU 5
	;[438] CONST SPR_YELLOW			= $0006
	SRCFILE "constants.bas",438
const_SPR_YELLOW:	EQU 6
	;[439] CONST SPR_WHITE				= $0007
	SRCFILE "constants.bas",439
const_SPR_WHITE:	EQU 7
	;[440] CONST SPR_GREY				= $1000
	SRCFILE "constants.bas",440
const_SPR_GREY:	EQU 4096
	;[441] CONST SPR_CYAN				= $1001
	SRCFILE "constants.bas",441
const_SPR_CYAN:	EQU 4097
	;[442] CONST SPR_ORANGE			= $1002
	SRCFILE "constants.bas",442
const_SPR_ORANGE:	EQU 4098
	;[443] CONST SPR_BROWN				= $1003
	SRCFILE "constants.bas",443
const_SPR_BROWN:	EQU 4099
	;[444] CONST SPR_PINK				= $1004
	SRCFILE "constants.bas",444
const_SPR_PINK:	EQU 4100
	;[445] CONST SPR_LIGHTBLUE			= $1005
	SRCFILE "constants.bas",445
const_SPR_LIGHTBLUE:	EQU 4101
	;[446] CONST SPR_YELLOWGREEN		= $1006
	SRCFILE "constants.bas",446
const_SPR_YELLOWGREEN:	EQU 4102
	;[447] CONST SPR_PURPLE			= $1007
	SRCFILE "constants.bas",447
const_SPR_PURPLE:	EQU 4103
	;[448] 
	SRCFILE "constants.bas",448
	;[449] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",449
	;[450] REM GRAM numbers.
	SRCFILE "constants.bas",450
	;[451] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",451
	;[452] REM Note: For use in the sprite command's parameter A.
	SRCFILE "constants.bas",452
	;[453] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",453
	;[454] CONST SPR00 				= $0800
	SRCFILE "constants.bas",454
const_SPR00:	EQU 2048
	;[455] CONST SPR01 				= $0808
	SRCFILE "constants.bas",455
const_SPR01:	EQU 2056
	;[456] CONST SPR02 				= $0810
	SRCFILE "constants.bas",456
const_SPR02:	EQU 2064
	;[457] CONST SPR03 				= $0818
	SRCFILE "constants.bas",457
const_SPR03:	EQU 2072
	;[458] CONST SPR04 				= $0820
	SRCFILE "constants.bas",458
const_SPR04:	EQU 2080
	;[459] CONST SPR05 				= $0828
	SRCFILE "constants.bas",459
const_SPR05:	EQU 2088
	;[460] CONST SPR06 				= $0830
	SRCFILE "constants.bas",460
const_SPR06:	EQU 2096
	;[461] CONST SPR07 				= $0838
	SRCFILE "constants.bas",461
const_SPR07:	EQU 2104
	;[462] CONST SPR08 				= $0840
	SRCFILE "constants.bas",462
const_SPR08:	EQU 2112
	;[463] CONST SPR09 				= $0848
	SRCFILE "constants.bas",463
const_SPR09:	EQU 2120
	;[464] CONST SPR10 				= $0850
	SRCFILE "constants.bas",464
const_SPR10:	EQU 2128
	;[465] CONST SPR11 				= $0858
	SRCFILE "constants.bas",465
const_SPR11:	EQU 2136
	;[466] CONST SPR12 				= $0860
	SRCFILE "constants.bas",466
const_SPR12:	EQU 2144
	;[467] CONST SPR13 				= $0868
	SRCFILE "constants.bas",467
const_SPR13:	EQU 2152
	;[468] CONST SPR14 				= $0870
	SRCFILE "constants.bas",468
const_SPR14:	EQU 2160
	;[469] CONST SPR15 				= $0878
	SRCFILE "constants.bas",469
const_SPR15:	EQU 2168
	;[470] CONST SPR16 				= $0880
	SRCFILE "constants.bas",470
const_SPR16:	EQU 2176
	;[471] CONST SPR17 				= $0888
	SRCFILE "constants.bas",471
const_SPR17:	EQU 2184
	;[472] CONST SPR18 				= $0890
	SRCFILE "constants.bas",472
const_SPR18:	EQU 2192
	;[473] CONST SPR19 				= $0898
	SRCFILE "constants.bas",473
const_SPR19:	EQU 2200
	;[474] CONST SPR20 				= $08A0
	SRCFILE "constants.bas",474
const_SPR20:	EQU 2208
	;[475] CONST SPR21 				= $08A8
	SRCFILE "constants.bas",475
const_SPR21:	EQU 2216
	;[476] CONST SPR22 				= $08B0
	SRCFILE "constants.bas",476
const_SPR22:	EQU 2224
	;[477] CONST SPR23 				= $08B8
	SRCFILE "constants.bas",477
const_SPR23:	EQU 2232
	;[478] CONST SPR24 				= $08C0
	SRCFILE "constants.bas",478
const_SPR24:	EQU 2240
	;[479] CONST SPR25 				= $08C8
	SRCFILE "constants.bas",479
const_SPR25:	EQU 2248
	;[480] CONST SPR26 				= $08D0
	SRCFILE "constants.bas",480
const_SPR26:	EQU 2256
	;[481] CONST SPR27 				= $08D8
	SRCFILE "constants.bas",481
const_SPR27:	EQU 2264
	;[482] CONST SPR28 				= $08E0
	SRCFILE "constants.bas",482
const_SPR28:	EQU 2272
	;[483] CONST SPR29 				= $08E8
	SRCFILE "constants.bas",483
const_SPR29:	EQU 2280
	;[484] CONST SPR30 				= $08F0
	SRCFILE "constants.bas",484
const_SPR30:	EQU 2288
	;[485] CONST SPR31 				= $08F8
	SRCFILE "constants.bas",485
const_SPR31:	EQU 2296
	;[486] CONST SPR32 				= $0900
	SRCFILE "constants.bas",486
const_SPR32:	EQU 2304
	;[487] CONST SPR33 				= $0908
	SRCFILE "constants.bas",487
const_SPR33:	EQU 2312
	;[488] CONST SPR34 				= $0910
	SRCFILE "constants.bas",488
const_SPR34:	EQU 2320
	;[489] CONST SPR35 				= $0918
	SRCFILE "constants.bas",489
const_SPR35:	EQU 2328
	;[490] CONST SPR36 				= $0920
	SRCFILE "constants.bas",490
const_SPR36:	EQU 2336
	;[491] CONST SPR37 				= $0928
	SRCFILE "constants.bas",491
const_SPR37:	EQU 2344
	;[492] CONST SPR38 				= $0930
	SRCFILE "constants.bas",492
const_SPR38:	EQU 2352
	;[493] CONST SPR39 				= $0938
	SRCFILE "constants.bas",493
const_SPR39:	EQU 2360
	;[494] CONST SPR40 				= $0940
	SRCFILE "constants.bas",494
const_SPR40:	EQU 2368
	;[495] CONST SPR41 				= $0948
	SRCFILE "constants.bas",495
const_SPR41:	EQU 2376
	;[496] CONST SPR42 				= $0950
	SRCFILE "constants.bas",496
const_SPR42:	EQU 2384
	;[497] CONST SPR43 				= $0958
	SRCFILE "constants.bas",497
const_SPR43:	EQU 2392
	;[498] CONST SPR44 				= $0960
	SRCFILE "constants.bas",498
const_SPR44:	EQU 2400
	;[499] CONST SPR45 				= $0968
	SRCFILE "constants.bas",499
const_SPR45:	EQU 2408
	;[500] CONST SPR46 				= $0970
	SRCFILE "constants.bas",500
const_SPR46:	EQU 2416
	;[501] CONST SPR47 				= $0978
	SRCFILE "constants.bas",501
const_SPR47:	EQU 2424
	;[502] CONST SPR48 				= $0980
	SRCFILE "constants.bas",502
const_SPR48:	EQU 2432
	;[503] CONST SPR49 				= $0988
	SRCFILE "constants.bas",503
const_SPR49:	EQU 2440
	;[504] CONST SPR50 				= $0990
	SRCFILE "constants.bas",504
const_SPR50:	EQU 2448
	;[505] CONST SPR51 				= $0998
	SRCFILE "constants.bas",505
const_SPR51:	EQU 2456
	;[506] CONST SPR52 				= $09A0
	SRCFILE "constants.bas",506
const_SPR52:	EQU 2464
	;[507] CONST SPR53 				= $09A8
	SRCFILE "constants.bas",507
const_SPR53:	EQU 2472
	;[508] CONST SPR54 				= $09B0
	SRCFILE "constants.bas",508
const_SPR54:	EQU 2480
	;[509] CONST SPR55 				= $09B8
	SRCFILE "constants.bas",509
const_SPR55:	EQU 2488
	;[510] CONST SPR56 				= $09C0
	SRCFILE "constants.bas",510
const_SPR56:	EQU 2496
	;[511] CONST SPR57 				= $09C8
	SRCFILE "constants.bas",511
const_SPR57:	EQU 2504
	;[512] CONST SPR58 				= $09D0
	SRCFILE "constants.bas",512
const_SPR58:	EQU 2512
	;[513] CONST SPR59 				= $09D8
	SRCFILE "constants.bas",513
const_SPR59:	EQU 2520
	;[514] CONST SPR60 				= $09E0
	SRCFILE "constants.bas",514
const_SPR60:	EQU 2528
	;[515] CONST SPR61 				= $09E8
	SRCFILE "constants.bas",515
const_SPR61:	EQU 2536
	;[516] CONST SPR62 				= $09F0
	SRCFILE "constants.bas",516
const_SPR62:	EQU 2544
	;[517] CONST SPR63 				= $09F8
	SRCFILE "constants.bas",517
const_SPR63:	EQU 2552
	;[518] 
	SRCFILE "constants.bas",518
	;[519] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",519
	;[520] REM Sprite collision.
	SRCFILE "constants.bas",520
	;[521] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",521
	;[522] REM Notes:
	SRCFILE "constants.bas",522
	;[523] REM - For use with variables COL0, COL1, COL2, COL3, COL4, COL5, COL6 and COL7.
	SRCFILE "constants.bas",523
	;[524] REM - More than one collision can occur simultaneously.
	SRCFILE "constants.bas",524
	;[525] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",525
	;[526] CONST HIT_SPRITE0			= $0001		' Sprite collided with sprite 0.
	SRCFILE "constants.bas",526
const_HIT_SPRITE0:	EQU 1
	;[527] CONST HIT_SPRITE1			= $0002		' Sprite collided with sprite 1.
	SRCFILE "constants.bas",527
const_HIT_SPRITE1:	EQU 2
	;[528] CONST HIT_SPRITE2			= $0004		' Sprite collided with sprite 2.
	SRCFILE "constants.bas",528
const_HIT_SPRITE2:	EQU 4
	;[529] CONST HIT_SPRITE3			= $0008		' Sprite collided with sprite 3.
	SRCFILE "constants.bas",529
const_HIT_SPRITE3:	EQU 8
	;[530] CONST HIT_SPRITE4			= $0010		' Sprite collided with sprite 4.
	SRCFILE "constants.bas",530
const_HIT_SPRITE4:	EQU 16
	;[531] CONST HIT_SPRITE5			= $0020		' Sprite collided with sprite 5.
	SRCFILE "constants.bas",531
const_HIT_SPRITE5:	EQU 32
	;[532] CONST HIT_SPRITE6			= $0040		' Sprite collided with sprite 6.
	SRCFILE "constants.bas",532
const_HIT_SPRITE6:	EQU 64
	;[533] CONST HIT_SPRITE7			= $0080		' Sprite collided with sprite 7.
	SRCFILE "constants.bas",533
const_HIT_SPRITE7:	EQU 128
	;[534] CONST HIT_BACKGROUND		= $0100		' Sprite collided with a background pixel.
	SRCFILE "constants.bas",534
const_HIT_BACKGROUND:	EQU 256
	;[535] CONST HIT_BORDER			= $0200		' Sprite collided with the top/bottom/left/right border.
	SRCFILE "constants.bas",535
const_HIT_BORDER:	EQU 512
	;[536] 
	SRCFILE "constants.bas",536
	;[537] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",537
	;[538] 
	SRCFILE "constants.bas",538
	;[539] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",539
	;[540] REM DISC - Compass.
	SRCFILE "constants.bas",540
	;[541] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",541
	;[542] REM   NW         N         NE
	SRCFILE "constants.bas",542
	;[543] REM     \   NNW  |  NNE   /
	SRCFILE "constants.bas",543
	;[544] REM       \      |      /
	SRCFILE "constants.bas",544
	;[545] REM         \    |    /
	SRCFILE "constants.bas",545
	;[546] REM    WNW    \  |  /    ENE
	SRCFILE "constants.bas",546
	;[547] REM             \|/
	SRCFILE "constants.bas",547
	;[548] REM  W ----------+---------- E
	SRCFILE "constants.bas",548
	;[549] REM             /|\ 
	SRCFILE "constants.bas",549
	;[550] REM    WSW    /  |  \    ESE
	SRCFILE "constants.bas",550
	;[554] REM         /    |    REM       /      |      REM     /   SSW  |  SSE   REM   SW         S         SE
	SRCFILE "constants.bas",554
	;[555] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",555
	;[556] REM Notes:
	SRCFILE "constants.bas",556
	;[557] REM - North points upwards on the hand controller.
	SRCFILE "constants.bas",557
	;[558] REM - Directions are listed in a clockwise manner.
	SRCFILE "constants.bas",558
	;[559] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",559
	;[560] CONST DISC_NORTH			= $0004
	SRCFILE "constants.bas",560
const_DISC_NORTH:	EQU 4
	;[561] CONST DISC_NORTH_NORTH_EAST = $0014
	SRCFILE "constants.bas",561
const_DISC_NORTH_NORTH_EAST:	EQU 20
	;[562] CONST DISC_NORTH_EAST		= $0016
	SRCFILE "constants.bas",562
const_DISC_NORTH_EAST:	EQU 22
	;[563] CONST DISC_EAST_NORTH_EAST	= $0006
	SRCFILE "constants.bas",563
const_DISC_EAST_NORTH_EAST:	EQU 6
	;[564] CONST DISC_EAST				= $0002
	SRCFILE "constants.bas",564
const_DISC_EAST:	EQU 2
	;[565] CONST DISC_EAST_SOUTH_EAST	= $0012
	SRCFILE "constants.bas",565
const_DISC_EAST_SOUTH_EAST:	EQU 18
	;[566] CONST DISC_SOUTH_EAST		= $0013
	SRCFILE "constants.bas",566
const_DISC_SOUTH_EAST:	EQU 19
	;[567] CONST DISC_SOUTH_SOUTH_EAST	= $0003
	SRCFILE "constants.bas",567
const_DISC_SOUTH_SOUTH_EAST:	EQU 3
	;[568] CONST DISC_SOUTH			= $0001
	SRCFILE "constants.bas",568
const_DISC_SOUTH:	EQU 1
	;[569] CONST DISC_SOUTH_SOUTH_WEST	= $0011
	SRCFILE "constants.bas",569
const_DISC_SOUTH_SOUTH_WEST:	EQU 17
	;[570] CONST DISC_SOUTH_WEST		= $0019
	SRCFILE "constants.bas",570
const_DISC_SOUTH_WEST:	EQU 25
	;[571] CONST DISC_WEST_SOUTH_WEST	= $0009
	SRCFILE "constants.bas",571
const_DISC_WEST_SOUTH_WEST:	EQU 9
	;[572] CONST DISC_WEST				= $0008
	SRCFILE "constants.bas",572
const_DISC_WEST:	EQU 8
	;[573] CONST DISC_WEST_NORTH_WEST	= $0018
	SRCFILE "constants.bas",573
const_DISC_WEST_NORTH_WEST:	EQU 24
	;[574] CONST DISC_NORTH_WEST		= $001C
	SRCFILE "constants.bas",574
const_DISC_NORTH_WEST:	EQU 28
	;[575] CONST DISC_NORTH_NORTH_WEST	= $000C
	SRCFILE "constants.bas",575
const_DISC_NORTH_NORTH_WEST:	EQU 12
	;[576] 
	SRCFILE "constants.bas",576
	;[577] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",577
	;[578] REM DISC - Compass abbreviated versions.
	SRCFILE "constants.bas",578
	;[579] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",579
	;[580] CONST DISC_N				= $0004
	SRCFILE "constants.bas",580
const_DISC_N:	EQU 4
	;[581] CONST DISC_NNE 				= $0014
	SRCFILE "constants.bas",581
const_DISC_NNE:	EQU 20
	;[582] CONST DISC_NE				= $0016
	SRCFILE "constants.bas",582
const_DISC_NE:	EQU 22
	;[583] CONST DISC_ENE				= $0006
	SRCFILE "constants.bas",583
const_DISC_ENE:	EQU 6
	;[584] CONST DISC_E				= $0002
	SRCFILE "constants.bas",584
const_DISC_E:	EQU 2
	;[585] CONST DISC_ESE				= $0012
	SRCFILE "constants.bas",585
const_DISC_ESE:	EQU 18
	;[586] CONST DISC_SE				= $0013
	SRCFILE "constants.bas",586
const_DISC_SE:	EQU 19
	;[587] CONST DISC_SSE				= $0003
	SRCFILE "constants.bas",587
const_DISC_SSE:	EQU 3
	;[588] CONST DISC_S				= $0001
	SRCFILE "constants.bas",588
const_DISC_S:	EQU 1
	;[589] CONST DISC_SSW				= $0011
	SRCFILE "constants.bas",589
const_DISC_SSW:	EQU 17
	;[590] CONST DISC_SW				= $0019
	SRCFILE "constants.bas",590
const_DISC_SW:	EQU 25
	;[591] CONST DISC_WSW				= $0009
	SRCFILE "constants.bas",591
const_DISC_WSW:	EQU 9
	;[592] CONST DISC_W				= $0008
	SRCFILE "constants.bas",592
const_DISC_W:	EQU 8
	;[593] CONST DISC_WNW				= $0018
	SRCFILE "constants.bas",593
const_DISC_WNW:	EQU 24
	;[594] CONST DISC_NW				= $001C
	SRCFILE "constants.bas",594
const_DISC_NW:	EQU 28
	;[595] CONST DISC_NNW				= $000C
	SRCFILE "constants.bas",595
const_DISC_NNW:	EQU 12
	;[596] 
	SRCFILE "constants.bas",596
	;[597] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",597
	;[598] REM DISC - Directions.
	SRCFILE "constants.bas",598
	;[599] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",599
	;[600] CONST DISC_UP				= $0004
	SRCFILE "constants.bas",600
const_DISC_UP:	EQU 4
	;[601] CONST DISC_UP_RIGHT			= $0016		' Up and right diagonal.
	SRCFILE "constants.bas",601
const_DISC_UP_RIGHT:	EQU 22
	;[602] CONST DISC_RIGHT			= $0002
	SRCFILE "constants.bas",602
const_DISC_RIGHT:	EQU 2
	;[603] CONST DISC_DOWN_RIGHT		= $0013		' Down  and right diagonal.
	SRCFILE "constants.bas",603
const_DISC_DOWN_RIGHT:	EQU 19
	;[604] CONST DISC_DOWN				= $0001
	SRCFILE "constants.bas",604
const_DISC_DOWN:	EQU 1
	;[605] CONST DISC_DOWN_LEFT		= $0019		' Down and left diagonal.
	SRCFILE "constants.bas",605
const_DISC_DOWN_LEFT:	EQU 25
	;[606] CONST DISC_LEFT				= $0008
	SRCFILE "constants.bas",606
const_DISC_LEFT:	EQU 8
	;[607] CONST DISC_UP_LEFT			= $001C		' Up and left diagonal.
	SRCFILE "constants.bas",607
const_DISC_UP_LEFT:	EQU 28
	;[608] 
	SRCFILE "constants.bas",608
	;[609] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",609
	;[610] REM DISK - Mask.
	SRCFILE "constants.bas",610
	;[611] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",611
	;[612] CONST DISK_MASK				= $001F
	SRCFILE "constants.bas",612
const_DISK_MASK:	EQU 31
	;[613] 
	SRCFILE "constants.bas",613
	;[614] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",614
	;[615] REM Controller - Keypad.
	SRCFILE "constants.bas",615
	;[616] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",616
	;[617] CONST KEYPAD_0				= 72
	SRCFILE "constants.bas",617
const_KEYPAD_0:	EQU 72
	;[618] CONST KEYPAD_1				= 129
	SRCFILE "constants.bas",618
const_KEYPAD_1:	EQU 129
	;[619] CONST KEYPAD_2				= 65
	SRCFILE "constants.bas",619
const_KEYPAD_2:	EQU 65
	;[620] CONST KEYPAD_3				= 33
	SRCFILE "constants.bas",620
const_KEYPAD_3:	EQU 33
	;[621] CONST KEYPAD_4				= 130
	SRCFILE "constants.bas",621
const_KEYPAD_4:	EQU 130
	;[622] CONST KEYPAD_5				= 66
	SRCFILE "constants.bas",622
const_KEYPAD_5:	EQU 66
	;[623] CONST KEYPAD_6				= 34
	SRCFILE "constants.bas",623
const_KEYPAD_6:	EQU 34
	;[624] CONST KEYPAD_7				= 132
	SRCFILE "constants.bas",624
const_KEYPAD_7:	EQU 132
	;[625] CONST KEYPAD_8				= 68
	SRCFILE "constants.bas",625
const_KEYPAD_8:	EQU 68
	;[626] CONST KEYPAD_9				= 36
	SRCFILE "constants.bas",626
const_KEYPAD_9:	EQU 36
	;[627] CONST KEYPAD_CLEAR			= 136
	SRCFILE "constants.bas",627
const_KEYPAD_CLEAR:	EQU 136
	;[628] CONST KEYPAD_ENTER			= 40
	SRCFILE "constants.bas",628
const_KEYPAD_ENTER:	EQU 40
	;[629] 
	SRCFILE "constants.bas",629
	;[630] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",630
	;[631] REM Controller - Pause buttons (1+9 or 3+7 held down simultaneously).
	SRCFILE "constants.bas",631
	;[632] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",632
	;[633] REM Notes:
	SRCFILE "constants.bas",633
	;[634] REM - Key codes for 3+7 and 1+9 are the same (165).
	SRCFILE "constants.bas",634
	;[635] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",635
	;[636] CONST KEYPAD_PAUSE			= (KEYPAD_1 XOR KEYPAD_9)
	SRCFILE "constants.bas",636
const_KEYPAD_PAUSE:	EQU 165
	;[637] 
	SRCFILE "constants.bas",637
	;[638] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",638
	;[639] REM Controller - Side buttons.
	SRCFILE "constants.bas",639
	;[640] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",640
	;[641] CONST BUTTON_TOP_LEFT		= $A0		' Top left and top right are the same button.
	SRCFILE "constants.bas",641
const_BUTTON_TOP_LEFT:	EQU 160
	;[642] CONST BUTTON_TOP_RIGHT		= $A0		' Note: Bit 6 is low. 
	SRCFILE "constants.bas",642
const_BUTTON_TOP_RIGHT:	EQU 160
	;[643] CONST BUTTON_BOTTOM_LEFT	= $60		' Note: Bit 7 is low.
	SRCFILE "constants.bas",643
const_BUTTON_BOTTOM_LEFT:	EQU 96
	;[644] CONST BUTTON_BOTTOM_RIGHT	= $C0		' Note: Bit 5 is low
	SRCFILE "constants.bas",644
const_BUTTON_BOTTOM_RIGHT:	EQU 192
	;[645] 
	SRCFILE "constants.bas",645
	;[646] REM Abbreviated versions.
	SRCFILE "constants.bas",646
	;[647] CONST BUTTON_1				= $A0		' Top left or top right.
	SRCFILE "constants.bas",647
const_BUTTON_1:	EQU 160
	;[648] CONST BUTTON_2				= $60		' Bottom left.
	SRCFILE "constants.bas",648
const_BUTTON_2:	EQU 96
	;[649] CONST BUTTON_3				= $C0		' Bottom right.
	SRCFILE "constants.bas",649
const_BUTTON_3:	EQU 192
	;[650] 
	SRCFILE "constants.bas",650
	;[651] REM Mask.
	SRCFILE "constants.bas",651
	;[652] CONST BUTTON_MASK			= $E0
	SRCFILE "constants.bas",652
const_BUTTON_MASK:	EQU 224
	;[653] 
	SRCFILE "constants.bas",653
	;[654] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",654
	;[655] 
	SRCFILE "constants.bas",655
	;[656] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",656
	;[657] REM Programmable Sound Generator (PSG)
	SRCFILE "constants.bas",657
	;[658] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",658
	;[659] REM Notes:
	SRCFILE "constants.bas",659
	;[660] REM - For use with the SOUND command
	SRCFILE "constants.bas",660
	;[661] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",661
	;[662] 
	SRCFILE "constants.bas",662
	;[663] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",663
	;[664] REM Internal sound hardware.
	SRCFILE "constants.bas",664
	;[665] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",665
	;[666] CONST PSG_CHANNELA		=0
	SRCFILE "constants.bas",666
const_PSG_CHANNELA:	EQU 0
	;[667] CONST PSG_CHANNELB		=1
	SRCFILE "constants.bas",667
const_PSG_CHANNELB:	EQU 1
	;[668] CONST PSG_CHANNELC		=2
	SRCFILE "constants.bas",668
const_PSG_CHANNELC:	EQU 2
	;[669] CONST PSG_ENVELOPE		=3
	SRCFILE "constants.bas",669
const_PSG_ENVELOPE:	EQU 3
	;[670] CONST PSG_MIXER			=4
	SRCFILE "constants.bas",670
const_PSG_MIXER:	EQU 4
	;[671] 
	SRCFILE "constants.bas",671
	;[672] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",672
	;[673] REM ECS sound hardware.
	SRCFILE "constants.bas",673
	;[674] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",674
	;[675] CONST PSG_ECS_CHANNELA	=5
	SRCFILE "constants.bas",675
const_PSG_ECS_CHANNELA:	EQU 5
	;[676] CONST PSG_ECS_CHANNELB	=6
	SRCFILE "constants.bas",676
const_PSG_ECS_CHANNELB:	EQU 6
	;[677] CONST PSG_ECS_CHANNELC	=7
	SRCFILE "constants.bas",677
const_PSG_ECS_CHANNELC:	EQU 7
	;[678] CONST PSG_ECS_ENVELOPE	=8
	SRCFILE "constants.bas",678
const_PSG_ECS_ENVELOPE:	EQU 8
	;[679] CONST PSG_ECS_MIXER		=9
	SRCFILE "constants.bas",679
const_PSG_ECS_MIXER:	EQU 9
	;[680] 
	SRCFILE "constants.bas",680
	;[681] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",681
	;[682] REM PSG - Volume control.
	SRCFILE "constants.bas",682
	;[683] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",683
	;[684] REM Notes:
	SRCFILE "constants.bas",684
	;[685] REM - For use in the volume field of the SOUND command.
	SRCFILE "constants.bas",685
	;[686] REM - Internal channels: PSG_CHANNELA, PSG_CHANNELB, PSG_CHANNELC
	SRCFILE "constants.bas",686
	;[687] REM - ECS channels: PSG_ECS_CHANNELA, PSG_ECS_CHANNELB, PSG_ECS_CHANNELC
	SRCFILE "constants.bas",687
	;[688] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",688
	;[689] CONST PSG_VOLUME_MAX		=15	' Maximum channel volume.
	SRCFILE "constants.bas",689
const_PSG_VOLUME_MAX:	EQU 15
	;[690] CONST PSG_ENVELOPE_ENABLE	=48	' Channel volume is controlled by envelope generator.
	SRCFILE "constants.bas",690
const_PSG_ENVELOPE_ENABLE:	EQU 48
	;[691] 
	SRCFILE "constants.bas",691
	;[692] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",692
	;[693] REM PSG - Mixer control.
	SRCFILE "constants.bas",693
	;[694] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",694
	;[695] REM Notes:
	SRCFILE "constants.bas",695
	;[696] REM - Internal channel: PSG_MIXER
	SRCFILE "constants.bas",696
	;[697] REM - EXS channel: PSG_ECS_MIXER
	SRCFILE "constants.bas",697
	;[698] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",698
	;[699] CONST PSG_TONE_CHANNELA_DISABLE		=$01	' Disable channel A tone.
	SRCFILE "constants.bas",699
const_PSG_TONE_CHANNELA_DISABLE:	EQU 1
	;[700] CONST PSG_TONE_CHANNELB_DISABLE		=$02	' Disable channel B tone.
	SRCFILE "constants.bas",700
const_PSG_TONE_CHANNELB_DISABLE:	EQU 2
	;[701] CONST PSG_TONE_CHANNELC_DISABLE		=$04	' Disable channel C tone.
	SRCFILE "constants.bas",701
const_PSG_TONE_CHANNELC_DISABLE:	EQU 4
	;[702] CONST PSG_NOISE_CHANNELA_DISABLE	=$08	' Disable channel A noise.
	SRCFILE "constants.bas",702
const_PSG_NOISE_CHANNELA_DISABLE:	EQU 8
	;[703] CONST PSG_NOISE_CHANNELB_DISABLE	=$10	' Disable channel B noise.
	SRCFILE "constants.bas",703
const_PSG_NOISE_CHANNELB_DISABLE:	EQU 16
	;[704] CONST PSG_NOISE_CHANNELC_DISABLE	=$20	' Disable channel C noise.
	SRCFILE "constants.bas",704
const_PSG_NOISE_CHANNELC_DISABLE:	EQU 32
	;[705] CONST PSG_MIXER_DEFAULT				=$38 	' All notes enabled. all noise disabled.
	SRCFILE "constants.bas",705
const_PSG_MIXER_DEFAULT:	EQU 56
	;[706] 
	SRCFILE "constants.bas",706
	;[707] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",707
	;[708] REM PSG - Envelope control.
	SRCFILE "constants.bas",708
	;[709] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",709
	;[710] REM Notes:
	SRCFILE "constants.bas",710
	;[711] REM - Internal channel: PSG_ENVELOPE
	SRCFILE "constants.bas",711
	;[712] REM - EXS channel: PSG_ECS_ENVELOPE
	SRCFILE "constants.bas",712
	;[713] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",713
	;[714] CONST PSG_ENVELOPE_HOLD								=$01
	SRCFILE "constants.bas",714
const_PSG_ENVELOPE_HOLD:	EQU 1
	;[715] CONST PSG_ENVELOPE_ALTERNATE						=$02
	SRCFILE "constants.bas",715
const_PSG_ENVELOPE_ALTERNATE:	EQU 2
	;[716] CONST PSG_ENVELOPE_ATTACK							=$04
	SRCFILE "constants.bas",716
const_PSG_ENVELOPE_ATTACK:	EQU 4
	;[717] CONST PSG_ENVELOPE_CONTINUE							=$08
	SRCFILE "constants.bas",717
const_PSG_ENVELOPE_CONTINUE:	EQU 8
	;[718] CONST PSG_ENVELOPE_SINGLE_SHOT_RAMP_DOWN_AND_OFF	=$00 '\______
	SRCFILE "constants.bas",718
const_PSG_ENVELOPE_SINGLE_SHOT_RAMP_DOWN_AND_OFF:	EQU 0
	;[719] CONST PSG_ENVELOPE_SINGLE_SHOT_RAMP_UP_AND_OFF		=$04 '/______
	SRCFILE "constants.bas",719
const_PSG_ENVELOPE_SINGLE_SHOT_RAMP_UP_AND_OFF:	EQU 4
	;[722] CONST PSG_ENVELOPE_CYCLE_RAMP_DOWN_SAWTOOTH			=$08 '\\\\\\CONST PSG_ENVELOPE_CYCLE_RAMP_DOWN_TRIANGLE			=$0A '\/\/\/CONST PSG_ENVELOPE_SINGLE_SHOT_RAMP_DOWN_AND_MAX	=$0B '\^^^^^^
	SRCFILE "constants.bas",722
const_PSG_ENVELOPE_CYCLE_RAMP_DOWN_SAWTOOTH:	EQU 8
	;[723] CONST PSG_ENVELOPE_CYCLE_RAMP_UP_SAWTOOTH			=$0C '///////
	SRCFILE "constants.bas",723
const_PSG_ENVELOPE_CYCLE_RAMP_UP_SAWTOOTH:	EQU 12
	;[724] CONST PSG_ENVELOPE_SINGLE_SHOT_RAMP_UP_AND_MAX		=$0D '/^^^^^^
	SRCFILE "constants.bas",724
const_PSG_ENVELOPE_SINGLE_SHOT_RAMP_UP_AND_MAX:	EQU 13
	;[725] CONST PSG_ENVELOPE_CYCLE_RAMP_UP_TRIANGLE			=$0E '/\/\/\/
	SRCFILE "constants.bas",725
const_PSG_ENVELOPE_CYCLE_RAMP_UP_TRIANGLE:	EQU 14
	;[726] 
	SRCFILE "constants.bas",726
	;[727] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",727
	;[728] 
	SRCFILE "constants.bas",728
	;[729] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",729
	;[730] REM Useful functions.
	SRCFILE "constants.bas",730
	;[731] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",731
	;[732] DEF FN screenpos(aColumn, aRow)		= (((aRow)*BACKGROUND_COLUMNS)+(aColumn))
	SRCFILE "constants.bas",732
	;[733] DEF FN screenaddr(aColumn, aRow)	= (BACKTAB_ADDR+(((aRow)*BACKGROUND_COLUMNS)+(aColumn)))
	SRCFILE "constants.bas",733
	;[734] 
	SRCFILE "constants.bas",734
	;[735] DEF FN setspritex(aSpriteNo,anXPosition)	= #mobshadow(aSpriteNo)=(#mobshadow(aSpriteNo) and $ff00)+anXPosition
	SRCFILE "constants.bas",735
	;[736] DEF FN setspritey(aSpriteNo,aYPosition)		= #mobshadow(aSpriteNo+8)=(#mobshadow(aSpriteNo+8) and $ff80)+aYPosition
	SRCFILE "constants.bas",736
	;[737] DEF FN resetsprite(aSpriteNo)				= sprite aSpriteNo, 0, 0, 0
	SRCFILE "constants.bas",737
	;[738] 
	SRCFILE "constants.bas",738
	;[739] REM /////////////////////////////////////////////////////////////////////////
	SRCFILE "constants.bas",739
	;[740] 
	SRCFILE "constants.bas",740
	;[741] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",741
	;[742] REM END
	SRCFILE "constants.bas",742
	;[743] REM -------------------------------------------------------------------------
	SRCFILE "constants.bas",743
	;ENDFILE
	;FILE MiNTY.bas
	;[21]  	
	SRCFILE "MiNTY.bas",21
	;[22]     ' Include Sound player library
	SRCFILE "MiNTY.bas",22
	;[23]     INCLUDE "SndPlayer.bas"
	SRCFILE "MiNTY.bas",23
	;FILE SndPlayer.bas
	;[1] 	DIM #SndAdd, #SndCmd
	SRCFILE "SndPlayer.bas",1
	;[2] 	DEF FN PlaySnd(SndName) = #SndAdd = VARPTR SndName(0)
	SRCFILE "SndPlayer.bas",2
	;[3] 	ON FRAME GOSUB PlaySndFn
	SRCFILE "SndPlayer.bas",3
	;[4] 	GOTO EndSnd
	SRCFILE "SndPlayer.bas",4
	B label_ENDSND
	;[5] 
	SRCFILE "SndPlayer.bas",5
	;[6] PlaySndFn: PROCEDURE
	SRCFILE "SndPlayer.bas",6
	; PLAYSNDFN
label_PLAYSNDFN:	PROC
	BEGIN
	;[7] 	IF (#SndAdd <> $0000) THEN
	SRCFILE "SndPlayer.bas",7
	MVI var_&SNDADD,R0
	TSTR R0
	BEQ T1
	;[8] 		#SndCmd = PEEK(#SndAdd)
	SRCFILE "SndPlayer.bas",8
	MOVR R0,R1
	MVI@ R1,R0
	MVO R0,var_&SNDCMD
	;[9] 		IF (#SndCmd = $0000) THEN
	SRCFILE "SndPlayer.bas",9
	TSTR R0
	BNE T2
	;[10] 			SOUND 2,100,0
	SRCFILE "SndPlayer.bas",10
	MVII #100,R0
	MVO R0,498
	SWAP R0
	MVO R0,502
	CLRR R0
	MVO R0,509
	;[11] 			SOUND 4,,$38
	SRCFILE "SndPlayer.bas",11
	MVII #56,R0
	MVO R0,504
	;[12] 			#SndAdd = $0000
	SRCFILE "SndPlayer.bas",12
	CLRR R0
	MVO R0,var_&SNDADD
	;[13] 		ELSE
	SRCFILE "SndPlayer.bas",13
	B T3
T2:
	;[14] 			SOUND 2, #SndCmd/16, #SndCmd%16
	SRCFILE "SndPlayer.bas",14
	MVI var_&SNDCMD,R0
	SLR R0,2
	SLR R0,2
	NOP
	MVO R0,498
	SWAP R0
	MVO R0,502
	MVI var_&SNDCMD,R0
	ANDI #15,R0
	MVO R0,509
	;[15] 			#SndAdd = #SndAdd+1
	SRCFILE "SndPlayer.bas",15
	MVI var_&SNDADD,R0
	INCR R0
	MVO R0,var_&SNDADD
	;[16] 			#SndCmd = PEEK(#SndAdd)
	SRCFILE "SndPlayer.bas",16
	MOVR R0,R1
	MVI@ R1,R0
	MVO R0,var_&SNDCMD
	;[17] 			SOUND 4, #SndCmd/256, #SndCmd%256
	SRCFILE "SndPlayer.bas",17
	SWAP R0
	ANDI #255,R0
	MVO R0,505
	MVI var_&SNDCMD,R0
	ANDI #255,R0
	MVO R0,504
	;[18] 			#SndAdd = #SndAdd+1
	SRCFILE "SndPlayer.bas",18
	MOVR R1,R0
	INCR R0
	MVO R0,var_&SNDADD
	;[19] 		END IF
	SRCFILE "SndPlayer.bas",19
T3:
	;[20] 	END IF
	SRCFILE "SndPlayer.bas",20
T1:
	;[21] 	END
	SRCFILE "SndPlayer.bas",21
	RETURN
	ENDP
	;[22] EndSnd:
	SRCFILE "SndPlayer.bas",22
	; ENDSND
label_ENDSND:	;ENDFILE
	;FILE MiNTY.bas
	;[24] 
	SRCFILE "MiNTY.bas",24
	;[25] 	DIM I,J,K,WaveFrame,Action
	SRCFILE "MiNTY.bas",25
	;[26]     DIM #F_FROM, #F_TO, #F_TOTAL
	SRCFILE "MiNTY.bas",26
	;[27]     DIM Input, Debounce
	SRCFILE "MiNTY.bas",27
	;[28]     DIM Selected_Entry, Max_Entry
	SRCFILE "MiNTY.bas",28
	;[29]     DIM #Disp_Color, #tmp
	SRCFILE "MiNTY.bas",29
	;[30]     DIM SelEnt_Start,SelEnt_Length
	SRCFILE "MiNTY.bas",30
	;[31]     DIM Volume
	SRCFILE "MiNTY.bas",31
	;[32] 
	SRCFILE "MiNTY.bas",32
	;[33] 	CONST DEBOUNCE_DELAY  = 4					' Number of cycles to detect button press
	SRCFILE "MiNTY.bas",33
const_DEBOUNCE_DELAY:	EQU 4
	;[34] 
	SRCFILE "MiNTY.bas",34
	;[35]     ' RAM addresses for exchanges with PI
	SRCFILE "MiNTY.bas",35
	;[36]     CONST ADDRESS_MAJOR     = $80FE
	SRCFILE "MiNTY.bas",36
const_ADDRESS_MAJOR:	EQU 33022
	;[37]     CONST ADDRESS_MINOR     = $80FF
	SRCFILE "MiNTY.bas",37
const_ADDRESS_MINOR:	EQU 33023
	;[38]     CONST ADDRESS_TVMODE    = $8100
	SRCFILE "MiNTY.bas",38
const_ADDRESS_TVMODE:	EQU 33024
	;[39]     CONST ADDRESS_ECS_PRES  = $8101
	SRCFILE "MiNTY.bas",39
const_ADDRESS_ECS_PRES:	EQU 33025
	;[40]     CONST ADDRESS_MaxSize   = $8102 ' Max supported ROM size in kB (16 bits)
	SRCFILE "MiNTY.bas",40
const_ADDRESS_MAXSIZE:	EQU 33026
	;[41]     CONST ADDRESS_AUDIO_VOL = $8104
	SRCFILE "MiNTY.bas",41
const_ADDRESS_AUDIO_VOL:	EQU 33028
	;[42]     CONST ADDRESS_JLP_EMU   = $8105
	SRCFILE "MiNTY.bas",42
const_ADDRESS_JLP_EMU:	EQU 33029
	;[43]     CONST ADDRESS_ECS_EMU   = $8106
	SRCFILE "MiNTY.bas",43
const_ADDRESS_ECS_EMU:	EQU 33030
	;[44]     CONST ADDRESS_VOICE_PRES= $8107
	SRCFILE "MiNTY.bas",44
const_ADDRESS_VOICE_PRES:	EQU 33031
	;[45]     CONST ADDRESS_VOICE_EMU = $8108
	SRCFILE "MiNTY.bas",45
const_ADDRESS_VOICE_EMU:	EQU 33032
	;[46]     CONST ADDRESS_status    = $8119
	SRCFILE "MiNTY.bas",46
const_ADDRESS_STATUS:	EQU 33049
	;[47]     CONST ADDRESS_dev       = $8120
	SRCFILE "MiNTY.bas",47
const_ADDRESS_DEV:	EQU 33056
	;[48]     CONST ADDRESS_has_sd    = $8121
	SRCFILE "MiNTY.bas",48
const_ADDRESS_HAS_SD:	EQU 33057
	;[49]     CONST ADDRESS_hw        = $8122
	SRCFILE "MiNTY.bas",49
const_ADDRESS_HW:	EQU 33058
	;[50]     CONST ADDRESS_sdpres    = $8123
	SRCFILE "MiNTY.bas",50
const_ADDRESS_SDPRES:	EQU 33059
	;[51]     CONST ADDRESS_flist     = $817F ' 10 files * 64 characters per file (640 bytes), end address is $83FF
	SRCFILE "MiNTY.bas",51
const_ADDRESS_FLIST:	EQU 33151
	;[52]     CONST ADDRESS_INFO_NUM  = $8400 ' address to store the total number of info pages
	SRCFILE "MiNTY.bas",52
const_ADDRESS_INFO_NUM:	EQU 33792
	;[53]     CONST ADDRESS_INFO_DISP = $8401 ' address to store the current displayed info page
	SRCFILE "MiNTY.bas",53
const_ADDRESS_INFO_DISP:	EQU 33793
	;[54]     CONST ADDRESS_INFO_PAGE = $8402 ' 10 lines of 19 characters = 190 bytes, end address is $84C0
	SRCFILE "MiNTY.bas",54
const_ADDRESS_INFO_PAGE:	EQU 33794
	;[55]     CONST ADDRESS_cmd       = $8889
	SRCFILE "MiNTY.bas",55
const_ADDRESS_CMD:	EQU 34953
	;[56]     CONST ADDRESS_err       = $888A
	SRCFILE "MiNTY.bas",56
const_ADDRESS_ERR:	EQU 34954
	;[57]     CONST ADDRESS_Select    = $8899
	SRCFILE "MiNTY.bas",57
const_ADDRESS_SELECT:	EQU 34969
	;[58]     CONST ADDRESS_ftype     = $9000
	SRCFILE "MiNTY.bas",58
const_ADDRESS_FTYPE:	EQU 36864
	;[59]     CONST ADDRESS_ffrom     = $9028 ' First displayed entry (16 bits)
	SRCFILE "MiNTY.bas",59
const_ADDRESS_FFROM:	EQU 36904
	;[60]     CONST ADDRESS_fto       = $9030 ' Last displayed entry (16 bits)
	SRCFILE "MiNTY.bas",60
const_ADDRESS_FTO:	EQU 36912
	;[61]     CONST ADDRESS_ftotal    = $9032 ' Total number of entries (16 bits)
	SRCFILE "MiNTY.bas",61
const_ADDRESS_FTOTAL:	EQU 36914
	;[62]     CONST ADDRESS_path      = $9100
	SRCFILE "MiNTY.bas",62
const_ADDRESS_PATH:	EQU 37120
	;[63]     CONST ADDRESS_section   = $9300
	SRCFILE "MiNTY.bas",63
const_ADDRESS_SECTION:	EQU 37632
	;[64]     
	SRCFILE "MiNTY.bas",64
	;[65]     ' PI current status
	SRCFILE "MiNTY.bas",65
	;[66]     CONST PI_STAT_BUZZY     = 1
	SRCFILE "MiNTY.bas",66
const_PI_STAT_BUZZY:	EQU 1
	;[67]     CONST PI_STAT_READY     = 0
	SRCFILE "MiNTY.bas",67
const_PI_STAT_READY:	EQU 0
	;[68]     ' Commands that can be sent to PI
	SRCFILE "MiNTY.bas",68
	;[69]     CONST CMD_NONE          = 0
	SRCFILE "MiNTY.bas",69
const_CMD_NONE:	EQU 0
	;[70]     CONST CMD_READFILELIST  = 1
	SRCFILE "MiNTY.bas",70
const_CMD_READFILELIST:	EQU 1
	;[71]     CONST CMD_RUNFILE       = 2
	SRCFILE "MiNTY.bas",71
const_CMD_RUNFILE:	EQU 2
	;[72]     CONST CMD_NEXTPAGE      = 3
	SRCFILE "MiNTY.bas",72
const_CMD_NEXTPAGE:	EQU 3
	;[73]     CONST CMD_PREVIOUSPAGE  = 4
	SRCFILE "MiNTY.bas",73
const_CMD_PREVIOUSPAGE:	EQU 4
	;[74]     CONST CMD_UPDIRECTORY   = 5
	SRCFILE "MiNTY.bas",74
const_CMD_UPDIRECTORY:	EQU 5
	;[75]     CONST CMD_READINFO      = 7
	SRCFILE "MiNTY.bas",75
const_CMD_READINFO:	EQU 7
	;[76]     CONST CMD_NEXTINFO      = 8
	SRCFILE "MiNTY.bas",76
const_CMD_NEXTINFO:	EQU 8
	;[77]     CONST CMD_PREVINFO      = 9
	SRCFILE "MiNTY.bas",77
const_CMD_PREVINFO:	EQU 9
	;[78] 
	SRCFILE "MiNTY.bas",78
	;[79]     ' Interface actions
	SRCFILE "MiNTY.bas",79
	;[80]     CONST ACTION_NONE          = 0
	SRCFILE "MiNTY.bas",80
const_ACTION_NONE:	EQU 0
	;[81]     CONST ACTION_SELECT        = 1
	SRCFILE "MiNTY.bas",81
const_ACTION_SELECT:	EQU 1
	;[82]     CONST ACTION_UP            = 2
	SRCFILE "MiNTY.bas",82
const_ACTION_UP:	EQU 2
	;[83]     CONST ACTION_DOWN          = 3
	SRCFILE "MiNTY.bas",83
const_ACTION_DOWN:	EQU 3
	;[84]     CONST ACTION_PAGEUP        = 4
	SRCFILE "MiNTY.bas",84
const_ACTION_PAGEUP:	EQU 4
	;[85]     CONST ACTION_PAGEDOWN      = 5
	SRCFILE "MiNTY.bas",85
const_ACTION_PAGEDOWN:	EQU 5
	;[86]     CONST ACTION_EXIT          = 6
	SRCFILE "MiNTY.bas",86
const_ACTION_EXIT:	EQU 6
	;[87]     CONST ACTION_DISPHELP      = 7
	SRCFILE "MiNTY.bas",87
const_ACTION_DISPHELP:	EQU 7
	;[88]     CONST ACTION_DISPINFO      = 8
	SRCFILE "MiNTY.bas",88
const_ACTION_DISPINFO:	EQU 8
	;[89]     CONST ACTION_DISPSETTINGS  = 9
	SRCFILE "MiNTY.bas",89
const_ACTION_DISPSETTINGS:	EQU 9
	;[90] 
	SRCFILE "MiNTY.bas",90
	;[91]     ' Type of mass storage devices
	SRCFILE "MiNTY.bas",91
	;[92]     CONST DEV_FLASH         = 0
	SRCFILE "MiNTY.bas",92
const_DEV_FLASH:	EQU 0
	;[93]     CONST DEV_SD            = 1
	SRCFILE "MiNTY.bas",93
const_DEV_SD:	EQU 1
	;[94]     ' Type of entry
	SRCFILE "MiNTY.bas",94
	;[95]     CONST TYPE_FILE         = 0
	SRCFILE "MiNTY.bas",95
const_TYPE_FILE:	EQU 0
	;[96]     CONST TYPE_DIR          = 1
	SRCFILE "MiNTY.bas",96
const_TYPE_DIR:	EQU 1
	;[97]     ' HW
	SRCFILE "MiNTY.bas",97
	;[98]     CONST PI_HW_UNKNOWN     = 0
	SRCFILE "MiNTY.bas",98
const_PI_HW_UNKNOWN:	EQU 0
	;[99]     CONST PI_HW_PIRTO       = 1
	SRCFILE "MiNTY.bas",99
const_PI_HW_PIRTO:	EQU 1
	;[100]     CONST PI_HW_PIRTO2      = 2
	SRCFILE "MiNTY.bas",100
const_PI_HW_PIRTO2:	EQU 2
	;[101]     CONST PI_HW_PIRTO2SD    = 3
	SRCFILE "MiNTY.bas",101
const_PI_HW_PIRTO2SD:	EQU 3
	;[102]     CONST PI_HW_PIRTO2DUO   = 4
	SRCFILE "MiNTY.bas",102
const_PI_HW_PIRTO2DUO:	EQU 4
	;[103]     CONST PI_HW_PINTY       = 5
	SRCFILE "MiNTY.bas",103
const_PI_HW_PINTY:	EQU 5
	;[104]     ' ERROR codes
	SRCFILE "MiNTY.bas",104
	;[105]     CONST ERR_NO_ERROR            = 0
	SRCFILE "MiNTY.bas",105
const_ERR_NO_ERROR:	EQU 0
	;[106]     CONST ERR_COULD_NOT_OPEN_FILE = 1
	SRCFILE "MiNTY.bas",106
const_ERR_COULD_NOT_OPEN_FILE:	EQU 1
	;[107]     CONST ERR_FILE_TO_BIG         = 2
	SRCFILE "MiNTY.bas",107
const_ERR_FILE_TO_BIG:	EQU 2
	;[108]     ' TV MODE
	SRCFILE "MiNTY.bas",108
	;[109]     CONST isPAL          = 0
	SRCFILE "MiNTY.bas",109
const_ISPAL:	EQU 0
	;[110]     CONST isNTSC         = 1
	SRCFILE "MiNTY.bas",110
const_ISNTSC:	EQU 1
	;[111] 
	SRCFILE "MiNTY.bas",111
	;[112]     CONST FNAME_LENGTH   = 64
	SRCFILE "MiNTY.bas",112
const_FNAME_LENGTH:	EQU 64
	;[113]     CONST INFO_LENGTH    = 19
	SRCFILE "MiNTY.bas",113
const_INFO_LENGTH:	EQU 19
	;[114] 
	SRCFILE "MiNTY.bas",114
	;[115]     DEF FN PI_STATUS = PEEK(ADDRESS_status)
	SRCFILE "MiNTY.bas",115
	;[116]     DEF FN PI_CMD(command) = POKE(ADDRESS_cmd),command
	SRCFILE "MiNTY.bas",116
	;[117]     DEF FN PI_HAS_SD = PEEK(ADDRESS_has_sd)
	SRCFILE "MiNTY.bas",117
	;[118]     DEF FN PI_SD_PRESENT = PEEK(ADDRESS_sdpres)
	SRCFILE "MiNTY.bas",118
	;[119]     DEF FN PI_SELECTDEVICE(device) = POKE(ADDRESS_dev),device
	SRCFILE "MiNTY.bas",119
	;[120]     DEF FN PI_CURRENTDEVICE = PEEK(ADDRESS_dev)
	SRCFILE "MiNTY.bas",120
	;[121]     DEF FN PI_SELECTENTRY(entry) = POKE(ADDRESS_Select),(entry+1)
	SRCFILE "MiNTY.bas",121
	;[122]     DEF FN PI_GETENTRY = PEEK(ADDRESS_Select)
	SRCFILE "MiNTY.bas",122
	;[123]     DEF FN PI_GET_FTYPE(file) = PEEK(ADDRESS_ftype+file)
	SRCFILE "MiNTY.bas",123
	;[124]     DEF FN PI_GET_FFROM  = ((PEEK(ADDRESS_ffrom)  * 256) + PEEK(ADDRESS_ffrom+1))
	SRCFILE "MiNTY.bas",124
	;[125]     DEF FN PI_GET_FTO    = ((PEEK(ADDRESS_fto)    * 256) + PEEK(ADDRESS_fto+1))
	SRCFILE "MiNTY.bas",125
	;[126]     DEF FN PI_GET_FTOTAL = ((PEEK(ADDRESS_ftotal) * 256) + PEEK(ADDRESS_ftotal+1))
	SRCFILE "MiNTY.bas",126
	;[127]     DEF FN PI_GET_HW     = PEEK(ADDRESS_hw)
	SRCFILE "MiNTY.bas",127
	;[128]     DEF FN PI_GET_ERROR  = PEEK(ADDRESS_err)
	SRCFILE "MiNTY.bas",128
	;[129]     DEF FN PI_GET_INFO_NUM = PEEK(ADDRESS_INFO_NUM)
	SRCFILE "MiNTY.bas",129
	;[130]     DEF FN PI_GET_INFO_DISP = PEEK(ADDRESS_INFO_DISP)
	SRCFILE "MiNTY.bas",130
	;[131]     DEF FN PI_SET_TVMODE(mode) = POKE(ADDRESS_TVMODE),mode
	SRCFILE "MiNTY.bas",131
	;[132]     DEF FN PI_SET_ECS_PRES(presence) = POKE(ADDRESS_ECS_PRES),presence
	SRCFILE "MiNTY.bas",132
	;[133]     DEF FN PI_SET_VOICE_PRES(presence) = POKE(ADDRESS_VOICE_PRES),presence
	SRCFILE "MiNTY.bas",133
	;[134]     DEF FN PI_SET_AUDIO_VOL(v) = POKE(ADDRESS_AUDIO_VOL),v
	SRCFILE "MiNTY.bas",134
	;[135]     DEF FN PI_GET_AUDIO_VOL = PEEK(ADDRESS_AUDIO_VOL)
	SRCFILE "MiNTY.bas",135
	;[136]     DEF FN PI_GET_MAXSIZE = ((PEEK(ADDRESS_MaxSize) * 256) + PEEK(ADDRESS_MaxSize+1))
	SRCFILE "MiNTY.bas",136
	;[137]     DEF FN PI_GET_JLP_EMU = PEEK(ADDRESS_JLP_EMU)
	SRCFILE "MiNTY.bas",137
	;[138]     DEF FN PI_GET_ECS_EMU = PEEK(ADDRESS_ECS_EMU)
	SRCFILE "MiNTY.bas",138
	;[139]     DEF FN PI_GET_VOICE_EMU = PEEK(ADDRESS_VOICE_EMU)
	SRCFILE "MiNTY.bas",139
	;[140]     DEF FN PI_GET_MAJOR = PEEK(ADDRESS_MAJOR)
	SRCFILE "MiNTY.bas",140
	;[141]     DEF FN PI_GET_MINOR = PEEK(ADDRESS_MINOR)
	SRCFILE "MiNTY.bas",141
	;[142] 
	SRCFILE "MiNTY.bas",142
	;[143]      ' Display splash screen
	SRCFILE "MiNTY.bas",143
	;[144] 	MODE 0,0,2,0,2
	SRCFILE "MiNTY.bas",144
	MVII #544,R0
	MVO R0,_color
	MVII #2,R0
	MVO R0,_mode_select
	;[145] 	WAIT
	SRCFILE "MiNTY.bas",145
	CALL _wait
	;[146] 	DEFINE 0,16,screen_bitmaps_0
	SRCFILE "MiNTY.bas",146
	CLRR R0
	MVO R0,_gram_target
	MVII #16,R0
	MVO R0,_gram_total
	MVII #label_SCREEN_BITMAPS_0,R0
	MVO R0,_gram_bitmap
	;[147] 	WAIT
	SRCFILE "MiNTY.bas",147
	CALL _wait
	;[148] 	DEFINE 16,16,screen_bitmaps_1
	SRCFILE "MiNTY.bas",148
	MVII #16,R0
	MVO R0,_gram_target
	MVO R0,_gram_total
	MVII #label_SCREEN_BITMAPS_1,R0
	MVO R0,_gram_bitmap
	;[149] 	WAIT
	SRCFILE "MiNTY.bas",149
	CALL _wait
	;[150] 	DEFINE 32,16,screen_bitmaps_2
	SRCFILE "MiNTY.bas",150
	MVII #32,R0
	MVO R0,_gram_target
	MVII #16,R0
	MVO R0,_gram_total
	MVII #label_SCREEN_BITMAPS_2,R0
	MVO R0,_gram_bitmap
	;[151] 	WAIT
	SRCFILE "MiNTY.bas",151
	CALL _wait
	;[152] 	SCREEN screen_cards,0,5,11,7,11
	SRCFILE "MiNTY.bas",152
	MVII #label_SCREEN_CARDS,R0
	PSHR R0
	MVII #517,R0
	PSHR R0
	MVII #11,R0
	PSHR R0
	MVII #7,R0
	PSHR R0
	MVII #11,R0
	CALL CPYBLK2
	;[153] 
	SRCFILE "MiNTY.bas",153
	;[154]     ' Display detected HW
	SRCFILE "MiNTY.bas",154
	;[155]     I = PI_GET_HW
	SRCFILE "MiNTY.bas",155
	MVI 33058,R0
	MVO R0,var_I
	;[156]     IF I=1 THEN 
	SRCFILE "MiNTY.bas",156
	MVI var_I,R0
	CMPI #1,R0
	BNE T4
	;[157]         PRINT AT SCREENPOS(0, 11) COLOR CS_WHITE,"PiRTO"
	SRCFILE "MiNTY.bas",157
	MVII #732,R0
	MVO R0,_screen
	MVII #7,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #984,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[158]     ELSEIF I=2 THEN 
	SRCFILE "MiNTY.bas",158
	B T5
T4:
	MVI var_I,R0
	CMPI #2,R0
	BNE T6
	;[159]         PRINT AT SCREENPOS(0, 11) COLOR CS_WHITE,"PiRTO II"
	SRCFILE "MiNTY.bas",159
	MVII #732,R0
	MVO R0,_screen
	MVII #7,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #984,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO R4,_screen
	;[160]     ELSEIF I=3 THEN 
	SRCFILE "MiNTY.bas",160
	B T5
T6:
	MVI var_I,R0
	CMPI #3,R0
	BNE T7
	;[161]         PRINT AT SCREENPOS(0, 11) COLOR CS_WHITE,"PiRTO II+SD"
	SRCFILE "MiNTY.bas",161
	MVII #732,R0
	MVO R0,_screen
	MVII #7,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #984,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #272,R0
	MVO@ R0,R4
	XORI #448,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[162]     ELSEIF I=4 THEN
	SRCFILE "MiNTY.bas",162
	B T5
T7:
	MVI var_I,R0
	CMPI #4,R0
	BNE T8
	;[163]         PRINT AT SCREENPOS(0, 11) COLOR CS_WHITE,"PiRTO II DUO"
	SRCFILE "MiNTY.bas",163
	MVII #732,R0
	MVO R0,_screen
	MVII #7,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #984,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[164]     ELSEIF I=5 THEN 
	SRCFILE "MiNTY.bas",164
	B T5
T8:
	MVI var_I,R0
	CMPI #5,R0
	BNE T9
	;[165]         PRINT AT SCREENPOS(0, 11) COLOR CS_WHITE,"PiNTY"
	SRCFILE "MiNTY.bas",165
	MVII #732,R0
	MVO R0,_screen
	MVII #7,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #824,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #104,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[166]     ELSE 
	SRCFILE "MiNTY.bas",166
	B T5
T9:
	;[167]         PRINT AT SCREENPOS(0, 11) COLOR CS_WHITE,"PiRTO II DUO    Unknown cart"
	SRCFILE "MiNTY.bas",167
	MVII #732,R0
	MVO R0,_screen
	MVII #7,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #984,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #984,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	XORI #192,R0
	MVO@ R0,R4
	XORI #200,R0
	MVO@ R0,R4
	XORI #624,R0
	MVO@ R0,R4
	XORI #536,R0
	MVO@ R0,R4
	XORI #16,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[168]     END IF
	SRCFILE "MiNTY.bas",168
T5:
	;[169] 
	SRCFILE "MiNTY.bas",169
	;[170]     ' Display firmware version number
	SRCFILE "MiNTY.bas",170
	;[171]     PRINT AT SCREENPOS(16,11) COLOR CS_YELLOW,"v",<1>PI_GET_MAJOR,".",<1>PI_GET_MINOR
	SRCFILE "MiNTY.bas",171
	MVII #748,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #688,R0
	XOR _color,R0
	MVO@ R0,R4
	MVO R4,_screen
	MVI 33022,R0
	MVII #1,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	MVI _screen,R4
	MVII #112,R0
	XOR _color,R0
	MVO@ R0,R4
	MVO R4,_screen
	MVI 33023,R0
	MVII #1,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	;[172]     
	SRCFILE "MiNTY.bas",172
	;[173]     ' Display text
	SRCFILE "MiNTY.bas",173
	;[174]     DEFINE 48,16,text_bitmaps_0
	SRCFILE "MiNTY.bas",174
	MVII #48,R0
	MVO R0,_gram_target
	MVII #16,R0
	MVO R0,_gram_total
	MVII #label_TEXT_BITMAPS_0,R0
	MVO R0,_gram_bitmap
	;[175]     FOR I=0 TO 15
	SRCFILE "MiNTY.bas",175
	CLRR R0
	MVO R0,var_I
T10:
	;[176]         #BACKTAB(182 +  I) = $0987 +  I * 8
	SRCFILE "MiNTY.bas",176
	MVI var_I,R0
	SLL R0,2
	ADDR R0,R0
	ADDI #2439,R0
	MVII #Q2+182,R3
	ADD var_I,R3
	MVO@ R0,R3
	;[177]     NEXT I
	SRCFILE "MiNTY.bas",177
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #15,R0
	BLE T10
	;[178] 
	SRCFILE "MiNTY.bas",178
	;[179]     PlaySnd(WelcomeSound)
	SRCFILE "MiNTY.bas",179
	MVII #label_WELCOMESOUND,R0
	MVO R0,var_&SNDADD
	;[180]     FOR I = 1 TO 60:WAIT:NEXT I
	SRCFILE "MiNTY.bas",180
	MVII #1,R0
	MVO R0,var_I
T11:
	CALL _wait
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #60,R0
	BLE T11
	;[181]     ' Next 10 animation frames for text
	SRCFILE "MiNTY.bas",181
	;[182]     FOR I=1 TO 10 
	SRCFILE "MiNTY.bas",182
	MVII #1,R0
	MVO R0,var_I
T12:
	;[183]         DEFINE 48,16,VARPTR text_bitmaps_0(64 * I)
	SRCFILE "MiNTY.bas",183
	MVII #48,R0
	MVO R0,_gram_target
	MVII #16,R0
	MVO R0,_gram_total
	MVII #label_TEXT_BITMAPS_0,R0
	MVI var_I,R1
	SLL R1,2
	SLL R1,2
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[184]         FOR J=0 TO 5:WAIT:NEXT J
	SRCFILE "MiNTY.bas",184
	CLRR R0
	MVO R0,var_J
T13:
	CALL _wait
	MVI var_J,R0
	INCR R0
	MVO R0,var_J
	CMPI #5,R0
	BLE T13
	;[185]     NEXT I
	SRCFILE "MiNTY.bas",185
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #10,R0
	BLE T12
	;[186] 
	SRCFILE "MiNTY.bas",186
	;[187] 	' Wait for card to be ready and minimum delay
	SRCFILE "MiNTY.bas",187
	;[188] 	I = 15
	SRCFILE "MiNTY.bas",188
	MVII #15,R0
	MVO R0,var_I
	;[189]     WHILE (PI_STATUS<>PI_STAT_READY) OR (I>0)
	SRCFILE "MiNTY.bas",189
T14:
	MVI 33049,R0
	TSTR R0
	MVII #65535,R0
	BNE T16
	INCR R0
T16:
	MVI var_I,R1
	CMPI #0,R1
	MVII #65535,R1
	BGT T17
	INCR R1
T17:
	COMR R1
	ANDR R1,R0
	COMR R1
	XORR R1,R0
	BEQ T15
	;[190]         IF I>0 THEN I = I - 1
	SRCFILE "MiNTY.bas",190
	MVI var_I,R0
	CMPI #0,R0
	BLE T18
	DECR R0
	MVO R0,var_I
T18:
	;[191]         WAIT
	SRCFILE "MiNTY.bas",191
	CALL _wait
	;[192]     WEND
	SRCFILE "MiNTY.bas",192
	B T14
T15:
	;[193] 
	SRCFILE "MiNTY.bas",193
	;[194]     ' Send INTY condfiguration to PI
	SRCFILE "MiNTY.bas",194
	;[195]     PI_SET_TVMODE(NTSC)
	SRCFILE "MiNTY.bas",195
	MVI _ntsc,R0
	ANDI #1,R0
	MVO R0,33024
	;[196]     PI_SET_ECS_PRES(ECS.AVAILABLE)
	SRCFILE "MiNTY.bas",196
	MVI _ntsc,R0
	SLR R0,1
	ANDI #1,R0
	MVO R0,33025
	;[197]     IF (VOICE.AVAILABLE = $8001) THEN PI_SET_VOICE_PRES(1) ELSE PI_SET_VOICE_PRES(0)
	SRCFILE "MiNTY.bas",197
	MVI 128,R0
	SARC R0,2
	SARC R0,2
	INCR R0
	CMPI #32769,R0
	BNE T19
	MVII #1,R0
	MVO R0,33031
	B T20
T19:
	CLRR R0
	MVO R0,33031
T20:
	;[198] 
	SRCFILE "MiNTY.bas",198
	;[199]     CLS
	SRCFILE "MiNTY.bas",199
	CALL CLRSCR
	;[200]     MODE 0,6,0,7,0
	SRCFILE "MiNTY.bas",200
	MVII #28678,R0
	MVO R0,_color
	MVII #2,R0
	MVO R0,_mode_select
	;[201]     ' load icons into GRAM
	SRCFILE "MiNTY.bas",201
	;[202]     DEFINE 0,2,Icons
	SRCFILE "MiNTY.bas",202
	CLRR R0
	MVO R0,_gram_target
	MVII #2,R0
	MVO R0,_gram_total
	MVII #label_ICONS,R0
	MVO R0,_gram_bitmap
	;[203]     WAIT
	SRCFILE "MiNTY.bas",203
	CALL _wait
	;[204]     ' load side slider graphics
	SRCFILE "MiNTY.bas",204
	;[205]     DEFINE 2,4,Slider
	SRCFILE "MiNTY.bas",205
	MVII #2,R0
	MVO R0,_gram_target
	MVII #4,R0
	MVO R0,_gram_total
	MVII #label_SLIDER,R0
	MVO R0,_gram_bitmap
	;[206]     WAIT
	SRCFILE "MiNTY.bas",206
	CALL _wait
	;[207]     ' load title wave
	SRCFILE "MiNTY.bas",207
	;[208]     DEFINE 6,1,Title_wave
	SRCFILE "MiNTY.bas",208
	MVII #6,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_TITLE_WAVE,R0
	MVO R0,_gram_bitmap
	;[209]     WAIT
	SRCFILE "MiNTY.bas",209
	CALL _wait
	;[210]     ' load title text graphics
	SRCFILE "MiNTY.bas",210
	;[211]     DEFINE 7,7,Title_text
	SRCFILE "MiNTY.bas",211
	MVII #7,R0
	MVO R0,_gram_target
	MVO R0,_gram_total
	MVII #label_TITLE_TEXT,R0
	MVO R0,_gram_bitmap
	;[212]     WAIT
	SRCFILE "MiNTY.bas",212
	CALL _wait
	;[213]     ' load help graphics
	SRCFILE "MiNTY.bas",213
	;[214]     DEFINE 14,3,Help_text
	SRCFILE "MiNTY.bas",214
	MVII #14,R0
	MVO R0,_gram_target
	MVII #3,R0
	MVO R0,_gram_total
	MVII #label_HELP_TEXT,R0
	MVO R0,_gram_bitmap
	;[215]     WAIT
	SRCFILE "MiNTY.bas",215
	CALL _wait
	;[216] 
	SRCFILE "MiNTY.bas",216
	;[217]     ' GRAM 17 to 22 are free
	SRCFILE "MiNTY.bas",217
	;[218] 
	SRCFILE "MiNTY.bas",218
	;[219]     ' load font into grams (23 to 63 are occupied)
	SRCFILE "MiNTY.bas",219
	;[220]     GOSUB Init_font
	SRCFILE "MiNTY.bas",220
	CALL label_INIT_FONT
	;[221] 
	SRCFILE "MiNTY.bas",221
	;[222]     ' Start up with selecting the last used entry
	SRCFILE "MiNTY.bas",222
	;[223]     Selected_Entry = PI_GETENTRY
	SRCFILE "MiNTY.bas",223
	MVI 34969,R0
	MVO R0,var_SELECTED_ENTRY
	;[224] 
	SRCFILE "MiNTY.bas",224
	;[225] '    GOSUB test_init
	SRCFILE "MiNTY.bas",225
	;[226] 
	SRCFILE "MiNTY.bas",226
	;[227] START:
	SRCFILE "MiNTY.bas",227
	; START
label_START:	;[228]     GOSUB DISPLAY_HEADER
	SRCFILE "MiNTY.bas",228
	CALL label_DISPLAY_HEADER
	;[229]     SCREEN Help_Cards,0,17,3,1,3
	SRCFILE "MiNTY.bas",229
	MVII #label_HELP_CARDS,R0
	PSHR R0
	MVII #529,R0
	PSHR R0
	MVII #3,R0
	PSHR R0
	MVII #1,R0
	PSHR R0
	MVII #3,R0
	CALL CPYBLK2
	;[230] 
	SRCFILE "MiNTY.bas",230
	;[231]     ' Display current path
	SRCFILE "MiNTY.bas",231
	;[232]     #tmp = PEEK(ADDRESS_path + 1)
	SRCFILE "MiNTY.bas",232
	MVI 37121,R0
	MVO R0,var_&TMP
	;[233]     ' First letter need to change Color Stack
	SRCFILE "MiNTY.bas",233
	;[234]     #BACKTAB(20) = ASCII_table(#tmp) + CS_DARKGREEN + $2000
	SRCFILE "MiNTY.bas",234
	MVII #label_ASCII_TABLE,R3
	ADD var_&TMP,R3
	MVI@ R3,R0
	ADDI #8196,R0
	MVO R0,Q2+20
	;[235]     FOR I = 1 TO 19
	SRCFILE "MiNTY.bas",235
	MVII #1,R0
	MVO R0,var_I
T21:
	;[236]         #tmp = PEEK(ADDRESS_path + I + 1)
	SRCFILE "MiNTY.bas",236
	MVI var_I,R1
	ADDI #37121,R1
	MVI@ R1,R0
	MVO R0,var_&TMP
	;[237]         #BACKTAB(20+I) = ASCII_table(#tmp) + CS_DARKGREEN
	SRCFILE "MiNTY.bas",237
	MVII #label_ASCII_TABLE,R3
	ADDR R0,R3
	MVI@ R3,R0
	ADDI #4,R0
	MVII #Q2+20,R3
	ADD var_I,R3
	MVO@ R0,R3
	;[238]     NEXT I
	SRCFILE "MiNTY.bas",238
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #19,R0
	BLE T21
	;[239] 
	SRCFILE "MiNTY.bas",239
	;[240]     ' Get current directory informations and display slider
	SRCFILE "MiNTY.bas",240
	;[241]     #f_from  = PI_GET_FFROM
	SRCFILE "MiNTY.bas",241
	MVI 36904,R0
	SWAP R0
	ANDI #65280,R0
	MVI 36905,R1
	ADDR R1,R0
	MVO R0,var_&F_FROM
	;[242]     #f_to    = PI_GET_FTO
	SRCFILE "MiNTY.bas",242
	MVI 36912,R0
	SWAP R0
	ANDI #65280,R0
	MVI 36913,R1
	ADDR R1,R0
	MVO R0,var_&F_TO
	;[243]     #f_total = PI_GET_FTOTAL  
	SRCFILE "MiNTY.bas",243
	MVI 36914,R0
	SWAP R0
	ANDI #65280,R0
	MVI 36915,R1
	ADDR R1,R0
	MVO R0,var_&F_TOTAL
	;[244] 
	SRCFILE "MiNTY.bas",244
	;[245]     ' Diplay Slider
	SRCFILE "MiNTY.bas",245
	;[246]     GOSUB DISPLAY_SLIDER
	SRCFILE "MiNTY.bas",246
	CALL label_DISPLAY_SLIDER
	;[247] 
	SRCFILE "MiNTY.bas",247
	;[248]     ' Display file list
	SRCFILE "MiNTY.bas",248
	;[249]     GOSUB DISPLAY_FILELIST
	SRCFILE "MiNTY.bas",249
	CALL label_DISPLAY_FILELIST
	;[250] 
	SRCFILE "MiNTY.bas",250
	;[251] MENU_LOOP:
	SRCFILE "MiNTY.bas",251
	; MENU_LOOP
label_MENU_LOOP:	;[252]     WAIT
	SRCFILE "MiNTY.bas",252
	CALL _wait
	;[253]     ' Update animation frame
	SRCFILE "MiNTY.bas",253
	;[254]     IF FRAME%8 = 0 THEN
	SRCFILE "MiNTY.bas",254
	MVI _frame,R0
	ANDI #7,R0
	BNE T22
	;[255]         WaveFrame = (WaveFrame+1)%4
	SRCFILE "MiNTY.bas",255
	MVI var_WAVEFRAME,R0
	INCR R0
	ANDI #3,R0
	MVO R0,var_WAVEFRAME
	;[256]         DEFINE 6,1,VARPTR Title_wave(WaveFrame * 4)
	SRCFILE "MiNTY.bas",256
	MVII #6,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_TITLE_WAVE,R0
	MVI var_WAVEFRAME,R1
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[257]     END IF
	SRCFILE "MiNTY.bas",257
T22:
	;[258] 
	SRCFILE "MiNTY.bas",258
	;[259]     ' Update selected file display is length > display size
	SRCFILE "MiNTY.bas",259
	;[260]     IF FRAME%16 = 0 THEN
	SRCFILE "MiNTY.bas",260
	MVI _frame,R0
	ANDI #15,R0
	BNE T23
	;[261]         GOSUB DISPLAY_SELECTED_ENTRY
	SRCFILE "MiNTY.bas",261
	CALL label_DISPLAY_SELECTED_ENTRY
	;[262]     END IF
	SRCFILE "MiNTY.bas",262
T23:
	;[263] 
	SRCFILE "MiNTY.bas",263
	;[264]     IF Debounce>0 THEN Debounce = Debounce-1:GOTO MENU_LOOP
	SRCFILE "MiNTY.bas",264
	MVI var_DEBOUNCE,R0
	CMPI #0,R0
	BLE T24
	DECR R0
	MVO R0,var_DEBOUNCE
	B label_MENU_LOOP
T24:
	;[265] 
	SRCFILE "MiNTY.bas",265
	;[266]     GOSUB GetAction
	SRCFILE "MiNTY.bas",266
	CALL label_GETACTION
	;[267] 
	SRCFILE "MiNTY.bas",267
	;[268]     ON Action GOTO M_NONE,M_SELECT,M_UP,M_DOWN,M_PAGEUP,M_PAGEDOWN,M_EXIT,M_DISPHELP,M_DISPINFO,M_DISPSETTINGS
	SRCFILE "MiNTY.bas",268
	MVI var_ACTION,R1
	CMPI #10,R1
	BC T26
	ADDI #T25,R1
	MVI@ R1,PC
T25:
	DECLE label_M_NONE
	DECLE label_M_SELECT
	DECLE label_M_UP
	DECLE label_M_DOWN
	DECLE label_M_PAGEUP
	DECLE label_M_PAGEDOWN
	DECLE label_M_EXIT
	DECLE label_M_DISPHELP
	DECLE label_M_DISPINFO
	DECLE label_M_DISPSETTINGS
T26:
	;[269] M_NONE:
	SRCFILE "MiNTY.bas",269
	; M_NONE
label_M_NONE:	;[270]     GOTO MENU_LOOP
	SRCFILE "MiNTY.bas",270
	B label_MENU_LOOP
	;[271] M_SELECT:
	SRCFILE "MiNTY.bas",271
	; M_SELECT
label_M_SELECT:	;[272]     GOSUB SELECT_ENTRY
	SRCFILE "MiNTY.bas",272
	CALL label_SELECT_ENTRY
	;[273]     GOTO START
	SRCFILE "MiNTY.bas",273
	B label_START
	;[274] M_UP:
	SRCFILE "MiNTY.bas",274
	; M_UP
label_M_UP:	;[275]     IF (Selected_Entry=0 and #f_from>0) THEN 
	SRCFILE "MiNTY.bas",275
	MVI var_SELECTED_ENTRY,R0
	TSTR R0
	MVII #65535,R0
	BEQ T28
	INCR R0
T28:
	MVI var_&F_FROM,R1
	CMPI #0,R1
	MVII #65535,R1
	BGT T29
	INCR R1
T29:
	ANDR R1,R0
	BEQ T27
	;[276]         ' last entry of previous page will be selected
	SRCFILE "MiNTY.bas",276
	;[277]         Selected_Entry = 9
	SRCFILE "MiNTY.bas",277
	MVII #9,R0
	MVO R0,var_SELECTED_ENTRY
	;[278]         GOSUB PREVIOUS_PAGE
	SRCFILE "MiNTY.bas",278
	CALL label_PREVIOUS_PAGE
	;[279]         GOTO START
	SRCFILE "MiNTY.bas",279
	B label_START
	;[280]     END IF
	SRCFILE "MiNTY.bas",280
T27:
	;[281]     IF Selected_Entry>0 THEN
	SRCFILE "MiNTY.bas",281
	MVI var_SELECTED_ENTRY,R0
	CMPI #0,R0
	BLE T30
	;[282]         GOSUB UNSELECT_ENTRY
	SRCFILE "MiNTY.bas",282
	CALL label_UNSELECT_ENTRY
	;[283]         Selected_Entry=Selected_Entry-1 
	SRCFILE "MiNTY.bas",283
	MVI var_SELECTED_ENTRY,R0
	DECR R0
	MVO R0,var_SELECTED_ENTRY
	;[284]         PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",284
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[285]         GOSUB DISPLAY_FILELIST
	SRCFILE "MiNTY.bas",285
	CALL label_DISPLAY_FILELIST
	;[286]     END IF
	SRCFILE "MiNTY.bas",286
T30:
	;[287]     GOTO MENU_LOOP
	SRCFILE "MiNTY.bas",287
	B label_MENU_LOOP
	;[288] M_DOWN:
	SRCFILE "MiNTY.bas",288
	; M_DOWN
label_M_DOWN:	;[289]     IF ((Selected_Entry=Max_Entry) AND (#f_to < #f_total)) THEN
	SRCFILE "MiNTY.bas",289
	MVI var_SELECTED_ENTRY,R0
	CMP var_MAX_ENTRY,R0
	MVII #65535,R0
	BEQ T32
	INCR R0
T32:
	MVI var_&F_TO,R1
	CMP var_&F_TOTAL,R1
	MVII #65535,R1
	BLT T33
	INCR R1
T33:
	ANDR R1,R0
	BEQ T31
	;[290]         ' first entry of next page will be selected
	SRCFILE "MiNTY.bas",290
	;[291]         GOSUB NEXT_PAGE
	SRCFILE "MiNTY.bas",291
	CALL label_NEXT_PAGE
	;[292]         GOTO START
	SRCFILE "MiNTY.bas",292
	B label_START
	;[293]     END IF
	SRCFILE "MiNTY.bas",293
T31:
	;[294]     IF Selected_Entry < Max_Entry THEN
	SRCFILE "MiNTY.bas",294
	MVI var_SELECTED_ENTRY,R0
	CMP var_MAX_ENTRY,R0
	BGE T34
	;[295]         GOSUB UNSELECT_ENTRY
	SRCFILE "MiNTY.bas",295
	CALL label_UNSELECT_ENTRY
	;[296]         Selected_Entry=Selected_Entry+1
	SRCFILE "MiNTY.bas",296
	MVI var_SELECTED_ENTRY,R0
	INCR R0
	MVO R0,var_SELECTED_ENTRY
	;[297]         PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",297
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[298]         GOSUB DISPLAY_FILELIST
	SRCFILE "MiNTY.bas",298
	CALL label_DISPLAY_FILELIST
	;[299]     END IF
	SRCFILE "MiNTY.bas",299
T34:
	;[300]     GOTO MENU_LOOP
	SRCFILE "MiNTY.bas",300
	B label_MENU_LOOP
	;[301] M_PAGEUP:
	SRCFILE "MiNTY.bas",301
	; M_PAGEUP
label_M_PAGEUP:	;[302]     IF (#f_from > 0) THEN
	SRCFILE "MiNTY.bas",302
	MVI var_&F_FROM,R0
	CMPI #0,R0
	BLE T35
	;[303]         GOSUB PREVIOUS_PAGE
	SRCFILE "MiNTY.bas",303
	CALL label_PREVIOUS_PAGE
	;[304]         GOTO START
	SRCFILE "MiNTY.bas",304
	B label_START
	;[305]     END IF
	SRCFILE "MiNTY.bas",305
T35:
	;[306]     GOTO MENU_LOOP
	SRCFILE "MiNTY.bas",306
	B label_MENU_LOOP
	;[307] M_PAGEDOWN:
	SRCFILE "MiNTY.bas",307
	; M_PAGEDOWN
label_M_PAGEDOWN:	;[308]     IF (#f_to < #f_total) THEN 
	SRCFILE "MiNTY.bas",308
	MVI var_&F_TO,R0
	CMP var_&F_TOTAL,R0
	BGE T36
	;[309]             GOSUB NEXT_PAGE
	SRCFILE "MiNTY.bas",309
	CALL label_NEXT_PAGE
	;[310]             GOTO START
	SRCFILE "MiNTY.bas",310
	B label_START
	;[311]     END IF
	SRCFILE "MiNTY.bas",311
T36:
	;[312]     GOTO MENU_LOOP
	SRCFILE "MiNTY.bas",312
	B label_MENU_LOOP
	;[313] M_EXIT:
	SRCFILE "MiNTY.bas",313
	; M_EXIT
label_M_EXIT:	;[314]     GOSUB UP_DIRECTORY
	SRCFILE "MiNTY.bas",314
	CALL label_UP_DIRECTORY
	;[315]     GOTO START
	SRCFILE "MiNTY.bas",315
	B label_START
	;[316] M_DISPHELP:
	SRCFILE "MiNTY.bas",316
	; M_DISPHELP
label_M_DISPHELP:	;[317]     GOSUB HELP_SCREEN
	SRCFILE "MiNTY.bas",317
	CALL label_HELP_SCREEN
	;[318]     GOTO START
	SRCFILE "MiNTY.bas",318
	B label_START
	;[319] M_DISPINFO:
	SRCFILE "MiNTY.bas",319
	; M_DISPINFO
label_M_DISPINFO:	;[320]     GOSUB INFO_SCREEN
	SRCFILE "MiNTY.bas",320
	CALL label_INFO_SCREEN
	;[321]     GOTO START
	SRCFILE "MiNTY.bas",321
	B label_START
	;[322] M_DISPSETTINGS:
	SRCFILE "MiNTY.bas",322
	; M_DISPSETTINGS
label_M_DISPSETTINGS:	;[323]     GOSUB SETTINGS_SCREEN
	SRCFILE "MiNTY.bas",323
	CALL label_SETTINGS_SCREEN
	;[324]     GOTO START
	SRCFILE "MiNTY.bas",324
	B label_START
	;[325] 
	SRCFILE "MiNTY.bas",325
	;[326] 
	SRCFILE "MiNTY.bas",326
	;[327] '
	SRCFILE "MiNTY.bas",327
	;[328] ' PROCEDURES
	SRCFILE "MiNTY.bas",328
	;[329] '
	SRCFILE "MiNTY.bas",329
	;[330] GetAction: PROCEDURE
	SRCFILE "MiNTY.bas",330
	; GETACTION
label_GETACTION:	PROC
	BEGIN
	;[331]     ' Get user input and return it in CONT variable
	SRCFILE "MiNTY.bas",331
	;[332]     Input = CONT
	SRCFILE "MiNTY.bas",332
	MVI 510,R0
	XOR 511,R0
	MVO R0,var_INPUT
	;[333]     Action = ACTION_NONE
	SRCFILE "MiNTY.bas",333
	CLRR R0
	MVO R0,var_ACTION
	;[334]     IF Input <> 0 THEN
	SRCFILE "MiNTY.bas",334
	MVI var_INPUT,R0
	TSTR R0
	BEQ T37
	;[335]         FOR I = 0 TO 30
	SRCFILE "MiNTY.bas",335
	CLRR R0
	MVO R0,var_I
T38:
	;[336]             IF Input = ContCode(I) THEN Action = MainAction(I):Debounce = DEBOUNCE_DELAY:RETURN
	SRCFILE "MiNTY.bas",336
	MVI var_INPUT,R0
	MVII #label_CONTCODE,R3
	ADD var_I,R3
	CMP@ R3,R0
	BNE T39
	ADDI #(label_MAINACTION-label_CONTCODE) AND $FFFF,R3
	MVI@ R3,R0
	MVO R0,var_ACTION
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	RETURN
T39:
	;[337]         NEXT I
	SRCFILE "MiNTY.bas",337
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #30,R0
	BLE T38
	;[338]     END IF
	SRCFILE "MiNTY.bas",338
T37:
	;[339]     END
	SRCFILE "MiNTY.bas",339
	RETURN
	ENDP
	;[340] 
	SRCFILE "MiNTY.bas",340
	;[341] NEXT_PAGE: PROCEDURE
	SRCFILE "MiNTY.bas",341
	; NEXT_PAGE
label_NEXT_PAGE:	PROC
	BEGIN
	;[342]     PI_CMD(CMD_NEXTPAGE)
	SRCFILE "MiNTY.bas",342
	MVII #3,R0
	MVO R0,34953
	;[343]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",343
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[344]     GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",344
	CALL label_WAIT_CARD_ANSWER
	;[345]     Selected_Entry = 0
	SRCFILE "MiNTY.bas",345
	CLRR R0
	MVO R0,var_SELECTED_ENTRY
	;[346]     END
	SRCFILE "MiNTY.bas",346
	RETURN
	ENDP
	;[347] 
	SRCFILE "MiNTY.bas",347
	;[348] PREVIOUS_PAGE: PROCEDURE
	SRCFILE "MiNTY.bas",348
	; PREVIOUS_PAGE
label_PREVIOUS_PAGE:	PROC
	BEGIN
	;[349]     PI_CMD(CMD_PREVIOUSPAGE)
	SRCFILE "MiNTY.bas",349
	MVII #4,R0
	MVO R0,34953
	;[350]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",350
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[351]     GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",351
	CALL label_WAIT_CARD_ANSWER
	;[352]     END
	SRCFILE "MiNTY.bas",352
	RETURN
	ENDP
	;[353] 
	SRCFILE "MiNTY.bas",353
	;[354] SETTINGS_SCREEN: PROCEDURE
	SRCFILE "MiNTY.bas",354
	; SETTINGS_SCREEN
label_SETTINGS_SCREEN:	PROC
	BEGIN
	;[355]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",355
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[356]     GOSUB DISPLAY_HEADER
	SRCFILE "MiNTY.bas",356
	CALL label_DISPLAY_HEADER
	;[357]     PRINT AT SCREENPOS(9, 0) COLOR CS_YELLOW, "Information"
	SRCFILE "MiNTY.bas",357
	MVII #521,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #328,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #824,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #248,R0
	MVO@ R0,R4
	XORI #96,R0
	MVO@ R0,R4
	XORI #168,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[358] 
	SRCFILE "MiNTY.bas",358
	;[359]     PRINT AT SCREENPOS( 1,2) COLOR CS_TAN, "Firmware"
	SRCFILE "MiNTY.bas",359
	MVII #553,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #304,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #888,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #248,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[360]     PRINT AT SCREENPOS(15,2) COLOR CS_DARKGREEN,"v",<1>PI_GET_MAJOR,".",<1>PI_GET_MINOR
	SRCFILE "MiNTY.bas",360
	MVII #567,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #688,R0
	XOR _color,R0
	MVO@ R0,R4
	MVO R4,_screen
	MVI 33022,R0
	MVII #1,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	MVI _screen,R4
	MVII #112,R0
	XOR _color,R0
	MVO@ R0,R4
	MVO R4,_screen
	MVI 33023,R0
	MVII #1,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	;[361]   
	SRCFILE "MiNTY.bas",361
	;[362]     PRINT AT SCREENPOS( 1,3)  COLOR CS_TAN, "Tv Standard"
	SRCFILE "MiNTY.bas",362
	MVII #573,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #416,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #784,R0
	MVO@ R0,R4
	XORI #688,R0
	MVO@ R0,R4
	XORI #408,R0
	MVO@ R0,R4
	XORI #824,R0
	MVO@ R0,R4
	XORI #168,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[363]     IF NTSC THEN 
	SRCFILE "MiNTY.bas",363
	MVI _ntsc,R0
	ANDI #1,R0
	BEQ T40
	;[364]         PRINT AT SCREENPOS(15, 3) COLOR CS_DARKGREEN,"NTSC"
	SRCFILE "MiNTY.bas",364
	MVII #587,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #368,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #56,R0
	MVO@ R0,R4
	XORI #128,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[365]     ELSE
	SRCFILE "MiNTY.bas",365
	B T41
T40:
	;[366]         PRINT AT SCREENPOS(16, 3) COLOR CS_DARKGREEN,"PAL"
	SRCFILE "MiNTY.bas",366
	MVII #588,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #384,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #104,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[367]     END IF
	SRCFILE "MiNTY.bas",367
T41:
	;[368] 
	SRCFILE "MiNTY.bas",368
	;[369]     PRINT AT SCREENPOS( 1, 4) COLOR CS_TAN, "JLP emulation"
	SRCFILE "MiNTY.bas",369
	MVII #593,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #336,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #192,R0
	MVO@ R0,R4
	XORI #200,R0
	MVO@ R0,R4
	XORI #104,R0
	MVO@ R0,R4
	XORI #168,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[370]     IF PI_GET_JLP_EMU THEN
	SRCFILE "MiNTY.bas",370
	MVI 33029,R0
	TSTR R0
	BEQ T42
	;[371]         PRINT AT SCREENPOS(16, 4) COLOR CS_DARKGREEN,"YES"
	SRCFILE "MiNTY.bas",371
	MVII #608,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #456,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[372]     ELSE
	SRCFILE "MiNTY.bas",372
	B T43
T42:
	;[373]         PRINT AT SCREENPOS(17, 4) COLOR CS_DARKGREEN,"NO"
	SRCFILE "MiNTY.bas",373
	MVII #609,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #368,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[374]     END IF
	SRCFILE "MiNTY.bas",374
T43:
	;[375] 
	SRCFILE "MiNTY.bas",375
	;[376]     PRINT AT SCREENPOS( 1, 5) COLOR CS_TAN, "Max ROM size"
	SRCFILE "MiNTY.bas",376
	MVII #613,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #360,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #864,R0
	MVO@ R0,R4
	XORI #200,R0
	MVO@ R0,R4
	XORI #704,R0
	MVO@ R0,R4
	XORI #400,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #16,R0
	MVO@ R0,R4
	XORI #360,R0
	MVO@ R0,R4
	XORI #664,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #248,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[377]     PRINT AT SCREENPOS(14, 5) COLOR CS_DARKGREEN, <3>PI_GET_MAXSIZE,"kB"
	SRCFILE "MiNTY.bas",377
	MVII #626,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI 33026,R0
	SWAP R0
	ANDI #65280,R0
	MVI 33027,R1
	ADDR R1,R0
	MVII #3,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	MVI _screen,R4
	MVII #600,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #840,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[378] 
	SRCFILE "MiNTY.bas",378
	;[379]     PRINT AT SCREENPOS( 1, 7) COLOR CS_TAN, "         PRES  EMU"
	SRCFILE "MiNTY.bas",379
	MVII #653,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	XORI #16,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	XORI #408,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #296,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #192,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[380]     PRINT AT SCREENPOS( 1, 8) COLOR CS_TAN, "ECS"
	SRCFILE "MiNTY.bas",380
	MVII #673,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #296,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #128,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[381]     PRINT AT SCREENPOS( 1, 9) COLOR CS_TAN, "iVoice"
	SRCFILE "MiNTY.bas",381
	MVII #693,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #584,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #1016,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[382]     IF ECS.AVAILABLE THEN 
	SRCFILE "MiNTY.bas",382
	MVI _ntsc,R0
	SLR R0,1
	ANDI #1,R0
	BEQ T44
	;[383]         PRINT AT SCREENPOS(11, 8) COLOR CS_DARKGREEN,"YES"
	SRCFILE "MiNTY.bas",383
	MVII #683,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #456,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[384]     ELSE
	SRCFILE "MiNTY.bas",384
	B T45
T44:
	;[385]         PRINT AT SCREENPOS(12, 8) COLOR CS_DARKGREEN,"NO"
	SRCFILE "MiNTY.bas",385
	MVII #684,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #368,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[386]     END IF
	SRCFILE "MiNTY.bas",386
T45:
	;[387]     IF PI_GET_ECS_EMU THEN
	SRCFILE "MiNTY.bas",387
	MVI 33030,R0
	TSTR R0
	BEQ T46
	;[388]         PRINT AT SCREENPOS(16, 8) COLOR CS_DARKGREEN,"YES"   
	SRCFILE "MiNTY.bas",388
	MVII #688,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #456,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[389]     ELSE
	SRCFILE "MiNTY.bas",389
	B T47
T46:
	;[390]         PRINT AT SCREENPOS(17, 8) COLOR CS_DARKGREEN,"NO"   
	SRCFILE "MiNTY.bas",390
	MVII #689,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #368,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[391]     END IF
	SRCFILE "MiNTY.bas",391
T47:
	;[392]     IF (VOICE.AVAILABLE = $8001) THEN 
	SRCFILE "MiNTY.bas",392
	MVI 128,R0
	SARC R0,2
	SARC R0,2
	INCR R0
	CMPI #32769,R0
	BNE T48
	;[393]         PRINT AT SCREENPOS(11, 9) COLOR CS_DARKGREEN,"YES"
	SRCFILE "MiNTY.bas",393
	MVII #703,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #456,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[394]     ELSE
	SRCFILE "MiNTY.bas",394
	B T49
T48:
	;[395]         PRINT AT SCREENPOS(12, 9) COLOR CS_DARKGREEN,"NO"
	SRCFILE "MiNTY.bas",395
	MVII #704,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #368,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[396]     END IF
	SRCFILE "MiNTY.bas",396
T49:
	;[397]     IF PI_GET_VOICE_EMU THEN
	SRCFILE "MiNTY.bas",397
	MVI 33032,R0
	TSTR R0
	BEQ T50
	;[398]         PRINT AT SCREENPOS(16, 9) COLOR CS_DARKGREEN,"YES"   
	SRCFILE "MiNTY.bas",398
	MVII #708,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #456,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #176,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[399]     ELSE
	SRCFILE "MiNTY.bas",399
	B T51
T50:
	;[400]         PRINT AT SCREENPOS(17, 9) COLOR CS_DARKGREEN,"NO"   
	SRCFILE "MiNTY.bas",400
	MVII #709,R0
	MVO R0,_screen
	MVII #4,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #368,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[401]     END IF    
	SRCFILE "MiNTY.bas",401
T51:
	;[402]     Volume = PI_GET_AUDIO_VOL
	SRCFILE "MiNTY.bas",402
	MVI 33028,R0
	MVO R0,var_VOLUME
	;[403]     PRINT AT SCREENPOS( 1, 10)  COLOR CS_TAN, "Volume  UP/DN"
	SRCFILE "MiNTY.bas",403
	MVII #713,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #432,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #968,R0
	MVO@ R0,R4
	XORI #24,R0
	MVO@ R0,R4
	XORI #200,R0
	MVO@ R0,R4
	XORI #192,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #504,R0
	MVO@ R0,R4
	XORI #344,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[404]     PRINT AT SCREENPOS(16, 10) COLOR CS_GREEN,<3>Volume
	SRCFILE "MiNTY.bas",404
	MVII #728,R0
	MVO R0,_screen
	MVII #5,R0
	MVO R0,_color
	MVI var_VOLUME,R0
	MVII #3,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	;[405] 
	SRCFILE "MiNTY.bas",405
	;[406] 
	SRCFILE "MiNTY.bas",406
	;[407]     PRINT AT SCREENPOS( 2,11) COLOR CS_YELLOW, "<CLEAR>  to exit"
	SRCFILE "MiNTY.bas",407
	MVII #734,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #224,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #504,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #32,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #352,R0
	MVO@ R0,R4
	XORI #240,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #672,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[408]     WHILE (CONT <> $88)  'CLEAR
	SRCFILE "MiNTY.bas",408
T52:
	MVI 510,R0
	XOR 511,R0
	CMPI #136,R0
	BEQ T53
	;[409]         IF PI_GET_ECS_EMU THEN
	SRCFILE "MiNTY.bas",409
	MVI 33030,R0
	TSTR R0
	BEQ T54
	;[410]             IF Debounce > 0 THEN
	SRCFILE "MiNTY.bas",410
	MVI var_DEBOUNCE,R0
	CMPI #0,R0
	BLE T55
	;[411]                 Debounce = Debounce - 1
	SRCFILE "MiNTY.bas",411
	DECR R0
	MVO R0,var_DEBOUNCE
	;[412]             ELSE
	SRCFILE "MiNTY.bas",412
	B T56
T55:
	;[413]                 GOSUB GetAction
	SRCFILE "MiNTY.bas",413
	CALL label_GETACTION
	;[414] 
	SRCFILE "MiNTY.bas",414
	;[415]                 IF ((ACTION = ACTION_DOWN) AND (Volume > 0)) THEN Volume = Volume - 1
	SRCFILE "MiNTY.bas",415
	MVI var_ACTION,R0
	CMPI #3,R0
	MVII #65535,R0
	BEQ T58
	INCR R0
T58:
	MVI var_VOLUME,R1
	CMPI #0,R1
	MVII #65535,R1
	BGT T59
	INCR R1
T59:
	ANDR R1,R0
	BEQ T57
	MVI var_VOLUME,R0
	DECR R0
	MVO R0,var_VOLUME
T57:
	;[416]                 IF (ACTION = ACTION_PAGEUP) THEN IF (Volume > 10) THEN Volume = Volume-10 ELSE Volume = 0
	SRCFILE "MiNTY.bas",416
	MVI var_ACTION,R0
	CMPI #4,R0
	BNE T60
	MVI var_VOLUME,R0
	CMPI #10,R0
	BLE T61
	SUBI #10,R0
	MVO R0,var_VOLUME
	B T62
T61:
	CLRR R0
	MVO R0,var_VOLUME
T62:
T60:
	;[417]                 IF ((ACTION = ACTION_UP) AND (Volume < 255)) THEN Volume = Volume + 1
	SRCFILE "MiNTY.bas",417
	MVI var_ACTION,R0
	CMPI #2,R0
	MVII #65535,R0
	BEQ T64
	INCR R0
T64:
	MVI var_VOLUME,R1
	CMPI #255,R1
	MVII #65535,R1
	BLT T65
	INCR R1
T65:
	ANDR R1,R0
	BEQ T63
	MVI var_VOLUME,R0
	INCR R0
	MVO R0,var_VOLUME
T63:
	;[418]                 IF (ACTION = ACTION_PAGEDOWN) THEN IF (Volume < 245) THEN Volume = Volume+10 ELSE Volume = 255
	SRCFILE "MiNTY.bas",418
	MVI var_ACTION,R0
	CMPI #5,R0
	BNE T66
	MVI var_VOLUME,R0
	CMPI #245,R0
	BGE T67
	ADDI #10,R0
	MVO R0,var_VOLUME
	B T68
T67:
	MVII #255,R0
	MVO R0,var_VOLUME
T68:
T66:
	;[419]                 PRINT AT SCREENPOS(16, 10) COLOR CS_GREEN,<3>Volume
	SRCFILE "MiNTY.bas",419
	MVII #728,R0
	MVO R0,_screen
	MVII #5,R0
	MVO R0,_color
	MVI var_VOLUME,R0
	MVII #3,R2
	MVI _color,R3
	MVI _screen,R4
	CALL PRNUM16.z
	MVO R4,_screen
	;[420]             END IF
	SRCFILE "MiNTY.bas",420
T56:
	;[421]         END IF
	SRCFILE "MiNTY.bas",421
T54:
	;[422]         IF FRAME%8 = 0 THEN
	SRCFILE "MiNTY.bas",422
	MVI _frame,R0
	ANDI #7,R0
	BNE T69
	;[423]             WaveFrame = (WaveFrame+1)%4
	SRCFILE "MiNTY.bas",423
	MVI var_WAVEFRAME,R0
	INCR R0
	ANDI #3,R0
	MVO R0,var_WAVEFRAME
	;[424]             DEFINE 6,1,VARPTR Title_wave(WaveFrame * 4)
	SRCFILE "MiNTY.bas",424
	MVII #6,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_TITLE_WAVE,R0
	MVI var_WAVEFRAME,R1
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[425]         END IF
	SRCFILE "MiNTY.bas",425
T69:
	;[426]         WAIT
	SRCFILE "MiNTY.bas",426
	CALL _wait
	;[427]     WEND
	SRCFILE "MiNTY.bas",427
	B T52
T53:
	;[428]     PI_SET_AUDIO_VOL(Volume)
	SRCFILE "MiNTY.bas",428
	MVI var_VOLUME,R0
	MVO R0,33028
	;[429]     Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",429
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[430]     END
	SRCFILE "MiNTY.bas",430
	RETURN
	ENDP
	;[431] 
	SRCFILE "MiNTY.bas",431
	;[432] HELP_SCREEN: PROCEDURE
	SRCFILE "MiNTY.bas",432
	; HELP_SCREEN
label_HELP_SCREEN:	PROC
	BEGIN
	;[433]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",433
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[434]     GOSUB DISPLAY_HEADER
	SRCFILE "MiNTY.bas",434
	CALL label_DISPLAY_HEADER
	;[435]     PRINT AT SCREENPOS(11,0) COLOR CS_YELLOW, "Main help"
	SRCFILE "MiNTY.bas",435
	MVII #523,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #360,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #864,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #56,R0
	MVO@ R0,R4
	XORI #624,R0
	MVO@ R0,R4
	XORI #576,R0
	MVO@ R0,R4
	XORI #104,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[436]     PRINT AT SCREENPOS(1,2) COLOR CS_TAN, "8 or UP      Go Up"
	SRCFILE "MiNTY.bas",436
	MVII #553,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #192,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #192,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #312,R0
	MVO@ R0,R4
	XORI #832,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #808,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[437]     PRINT AT SCREENPOS(1,3) COLOR CS_TAN, "0 or DN      Go Dn"
	SRCFILE "MiNTY.bas",437
	MVII #573,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #128,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #128,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	XORI #368,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #312,R0
	MVO@ R0,R4
	XORI #832,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #848,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[438]     PRINT AT SCREENPOS(1,4) COLOR CS_TAN, "7 or B-UP  Page Up"
	SRCFILE "MiNTY.bas",438
	MVII #593,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #184,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #272,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	XORI #448,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	XORI #904,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #16,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #808,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[439]     PRINT AT SCREENPOS(1,5) COLOR CS_TAN, "9 or B-DN  Page Dn"
	SRCFILE "MiNTY.bas",439
	MVII #613,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #200,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #200,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #272,R0
	MVO@ R0,R4
	XORI #376,R0
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	XORI #368,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	XORI #904,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #16,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #848,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[440]     PRINT AT SCREENPOS(1,6) COLOR CS_TAN, "2        File Info"
	SRCFILE "MiNTY.bas",440
	MVII #633,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #144,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #144,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #304,R0
	MVO@ R0,R4
	XORI #888,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #328,R0
	MVO@ R0,R4
	XORI #824,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[441]     PRINT AT SCREENPOS(1,7) COLOR CS_TAN, "3         Settings"    
	SRCFILE "MiNTY.bas",441
	MVII #653,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #152,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	XORI #408,R0
	MVO@ R0,R4
	XORI #944,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #56,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #160,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[442]     PRINT AT SCREENPOS(1,8) COLOR CS_TAN, "CLEAR       Dir Up"
	SRCFILE "MiNTY.bas",442
	MVII #673,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #280,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #32,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #400,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #872,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #808,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[443]     PRINT AT SCREENPOS(1,9) COLOR CS_TAN, "ENTER       Select"
	SRCFILE "MiNTY.bas",443
	MVII #693,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #296,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #88,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	XORI #400,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #408,R0
	MVO@ R0,R4
	XORI #944,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #48,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[444]     PRINT AT SCREENPOS( 2,11) COLOR CS_YELLOW, "<CLEAR>  to exit"
	SRCFILE "MiNTY.bas",444
	MVII #734,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #224,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #504,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #32,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #352,R0
	MVO@ R0,R4
	XORI #240,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #672,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[445]     WHILE (CONT <> $88)  'CLEAR
	SRCFILE "MiNTY.bas",445
T70:
	MVI 510,R0
	XOR 511,R0
	CMPI #136,R0
	BEQ T71
	;[446]         IF FRAME%8 = 0 THEN
	SRCFILE "MiNTY.bas",446
	MVI _frame,R0
	ANDI #7,R0
	BNE T72
	;[447]             WaveFrame = (WaveFrame+1)%4
	SRCFILE "MiNTY.bas",447
	MVI var_WAVEFRAME,R0
	INCR R0
	ANDI #3,R0
	MVO R0,var_WAVEFRAME
	;[448]             DEFINE 6,1,VARPTR Title_wave(WaveFrame * 4)
	SRCFILE "MiNTY.bas",448
	MVII #6,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_TITLE_WAVE,R0
	MVI var_WAVEFRAME,R1
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[449]         END IF
	SRCFILE "MiNTY.bas",449
T72:
	;[450]         WAIT
	SRCFILE "MiNTY.bas",450
	CALL _wait
	;[451]     WEND
	SRCFILE "MiNTY.bas",451
	B T70
T71:
	;[452]     Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",452
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[453]     END
	SRCFILE "MiNTY.bas",453
	RETURN
	ENDP
	;[454] 
	SRCFILE "MiNTY.bas",454
	;[455] INFO_HELP_SCREEN: PROCEDURE
	SRCFILE "MiNTY.bas",455
	; INFO_HELP_SCREEN
label_INFO_HELP_SCREEN:	PROC
	BEGIN
	;[456]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",456
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[457]     GOSUB DISPLAY_HEADER
	SRCFILE "MiNTY.bas",457
	CALL label_DISPLAY_HEADER
	;[458]     PRINT AT SCREENPOS(11,0) COLOR CS_YELLOW, "Info help"
	SRCFILE "MiNTY.bas",458
	MVII #523,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #328,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #824,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #576,R0
	MVO@ R0,R4
	XORI #104,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[459]     PRINT AT SCREENPOS(1,4) COLOR CS_TAN, "8 or UP      Go Up"
	SRCFILE "MiNTY.bas",459
	MVII #593,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #192,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #192,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #384,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #312,R0
	MVO@ R0,R4
	XORI #832,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #424,R0
	MVO@ R0,R4
	XORI #808,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[460]     PRINT AT SCREENPOS(1,5) COLOR CS_TAN, "0 or DN      Go Dn"
	SRCFILE "MiNTY.bas",460
	MVII #613,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #128,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #128,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	XORI #368,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #312,R0
	MVO@ R0,R4
	XORI #832,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #288,R0
	MVO@ R0,R4
	XORI #848,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[461]     PRINT AT SCREENPOS(1,8) COLOR CS_TAN, "CLEAR         EXIT"
	SRCFILE "MiNTY.bas",461
	MVII #673,R0
	MVO R0,_screen
	MVII #3,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #280,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #32,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #400,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	XORI #296,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[462]     PRINT AT SCREENPOS( 2,11) COLOR CS_YELLOW, "<CLEAR>  to exit"
	SRCFILE "MiNTY.bas",462
	MVII #734,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #224,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #504,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #32,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #352,R0
	MVO@ R0,R4
	XORI #240,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #672,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #232,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[463]     WHILE (CONT <> $88)  'CLEAR
	SRCFILE "MiNTY.bas",463
T73:
	MVI 510,R0
	XOR 511,R0
	CMPI #136,R0
	BEQ T74
	;[464]         IF FRAME%8 = 0 THEN
	SRCFILE "MiNTY.bas",464
	MVI _frame,R0
	ANDI #7,R0
	BNE T75
	;[465]             WaveFrame = (WaveFrame+1)%4
	SRCFILE "MiNTY.bas",465
	MVI var_WAVEFRAME,R0
	INCR R0
	ANDI #3,R0
	MVO R0,var_WAVEFRAME
	;[466]             DEFINE 6,1,VARPTR Title_wave(WaveFrame * 4)
	SRCFILE "MiNTY.bas",466
	MVII #6,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_TITLE_WAVE,R0
	MVI var_WAVEFRAME,R1
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[467]         END IF
	SRCFILE "MiNTY.bas",467
T75:
	;[468]         WAIT
	SRCFILE "MiNTY.bas",468
	CALL _wait
	;[469]     WEND
	SRCFILE "MiNTY.bas",469
	B T73
T74:
	;[470]     Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",470
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[471]     ' restore HELP display
	SRCFILE "MiNTY.bas",471
	;[472]     PRINT AT SCREENPOS(11,0) COLOR CS_YELLOW, "         "
	SRCFILE "MiNTY.bas",472
	MVII #523,R0
	MVO R0,_screen
	MVII #6,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO R4,_screen
	;[473]     SCREEN Help_Cards,0,17,3,1,3
	SRCFILE "MiNTY.bas",473
	MVII #label_HELP_CARDS,R0
	PSHR R0
	MVII #529,R0
	PSHR R0
	MVII #3,R0
	PSHR R0
	MVII #1,R0
	PSHR R0
	MVII #3,R0
	CALL CPYBLK2
	;[474]     END
	SRCFILE "MiNTY.bas",474
	RETURN
	ENDP
	;[475] 
	SRCFILE "MiNTY.bas",475
	;[476] DISP_INFO: PROCEDURE
	SRCFILE "MiNTY.bas",476
	; DISP_INFO
label_DISP_INFO:	PROC
	BEGIN
	;[477]     ' Display current information screen
	SRCFILE "MiNTY.bas",477
	;[478]     #f_from  = PI_GET_INFO_DISP 
	SRCFILE "MiNTY.bas",478
	MVI 33793,R0
	MVO R0,var_&F_FROM
	;[479]     #f_total = PI_GET_INFO_NUM
	SRCFILE "MiNTY.bas",479
	MVI 33792,R0
	MVO R0,var_&F_TOTAL
	;[480]     #f_to    = PI_GET_INFO_DISP+1
	SRCFILE "MiNTY.bas",480
	MVI 33793,R0
	INCR R0
	MVO R0,var_&F_TO
	;[481]     GOSUB DISPLAY_SLIDER
	SRCFILE "MiNTY.bas",481
	CALL label_DISPLAY_SLIDER
	;[482] 	#Disp_Color = CS_WHITE
	SRCFILE "MiNTY.bas",482
	MVII #7,R0
	MVO R0,var_&DISP_COLOR
	;[483] 	
	SRCFILE "MiNTY.bas",483
	;[484]     FOR J=0 TO 9
	SRCFILE "MiNTY.bas",484
	CLRR R0
	MVO R0,var_J
T76:
	;[485]         FOR I=0 TO INFO_LENGTH - 1
	SRCFILE "MiNTY.bas",485
	CLRR R0
	MVO R0,var_I
T77:
	;[486]             #tmp = PEEK((ADDRESS_INFO_PAGE+I)+INFO_LENGTH*J)
	SRCFILE "MiNTY.bas",486
	MVI var_I,R1
	ADDI #33794,R1
	MVI var_J,R2
	MULT R2,R4,19
	ADDR R2,R1
	MVI@ R1,R0
	MVO R0,var_&TMP
	;[487]             IF #tmp = 255 THEN #tmp = 0
	SRCFILE "MiNTY.bas",487
	CMPI #255,R0
	BNE T78
	CLRR R0
	MVO R0,var_&TMP
T78:
	;[488] 			IF (I + J = 0) THEN #Disp_Color = CS_WHITE + $2000 ELSE #Disp_Color = CS_WHITE
	SRCFILE "MiNTY.bas",488
	MVI var_I,R0
	ADD var_J,R0
	BNE T79
	MVII #8199,R0
	MVO R0,var_&DISP_COLOR
	B T80
T79:
	MVII #7,R0
	MVO R0,var_&DISP_COLOR
T80:
	;[489]             #BACKTAB(40 + J*20 + I) = ASCII_table(#tmp) + #Disp_Color
	SRCFILE "MiNTY.bas",489
	MVII #Q2,R0
	MVI var_J,R1
	MULT R1,R4,20
	ADDI #40,R1
	ADD var_I,R1
	ADDR R1,R0
	MVII #label_ASCII_TABLE,R3
	ADD var_&TMP,R3
	MVI@ R3,R1
	ADD var_&DISP_COLOR,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[490]         NEXT I  
	SRCFILE "MiNTY.bas",490
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #18,R0
	BLE T77
	;[491]     NEXT J
	SRCFILE "MiNTY.bas",491
	MVI var_J,R0
	INCR R0
	MVO R0,var_J
	CMPI #9,R0
	BLE T76
	;[492] 	
	SRCFILE "MiNTY.bas",492
	;[493] 	' Display section in title bar
	SRCFILE "MiNTY.bas",493
	;[494]     #tmp = PEEK(ADDRESS_section) AND $7F
	SRCFILE "MiNTY.bas",494
	MVI 37632,R0
	ANDI #127,R0
	MVO R0,var_&TMP
	;[495]     ' First letter need to change Color Stack
	SRCFILE "MiNTY.bas",495
	;[496]     #BACKTAB(20) = ASCII_table(#tmp) + CS_GREEN + $2000
	SRCFILE "MiNTY.bas",496
	MVII #label_ASCII_TABLE,R3
	ADDR R0,R3
	MVI@ R3,R0
	ADDI #8197,R0
	MVO R0,Q2+20
	;[497]     FOR I = 1 TO 19
	SRCFILE "MiNTY.bas",497
	MVII #1,R0
	MVO R0,var_I
T81:
	;[498]         #tmp = PEEK(ADDRESS_section + I) AND $7F
	SRCFILE "MiNTY.bas",498
	MVI var_I,R1
	ADDI #37632,R1
	MVI@ R1,R0
	ANDI #127,R0
	MVO R0,var_&TMP
	;[499]         #BACKTAB(20+I) = ASCII_table(#tmp) + CS_GREEN
	SRCFILE "MiNTY.bas",499
	MVII #label_ASCII_TABLE,R3
	ADDR R0,R3
	MVI@ R3,R0
	ADDI #5,R0
	MVII #Q2+20,R3
	ADD var_I,R3
	MVO@ R0,R3
	;[500]     NEXT I
	SRCFILE "MiNTY.bas",500
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #19,R0
	BLE T81
	;[501] 	
	SRCFILE "MiNTY.bas",501
	;[502]     END
	SRCFILE "MiNTY.bas",502
	RETURN
	ENDP
	;[503] 
	SRCFILE "MiNTY.bas",503
	;[504] INFO_SCREEN: PROCEDURE
	SRCFILE "MiNTY.bas",504
	; INFO_SCREEN
label_INFO_SCREEN:	PROC
	BEGIN
	;[505]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",505
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[506]     IF PI_GET_FTYPE(Selected_Entry) <> TYPE_DIR THEN
	SRCFILE "MiNTY.bas",506
	MVI var_SELECTED_ENTRY,R1
	ADDI #36864,R1
	MVI@ R1,R0
	CMPI #1,R0
	BEQ T82
	;[507]         PI_SELECTENTRY(Selected_Entry)
	SRCFILE "MiNTY.bas",507
	MVI var_SELECTED_ENTRY,R0
	INCR R0
	MVO R0,34969
	;[508]         PI_CMD(CMD_READINFO)
	SRCFILE "MiNTY.bas",508
	MVII #7,R0
	MVO R0,34953
	;[509]         GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",509
	CALL label_WAIT_CARD_ANSWER
	;[510]         IF PI_GET_INFO_NUM > 0 THEN
	SRCFILE "MiNTY.bas",510
	MVI 33792,R0
	CMPI #0,R0
	BLE T83
	;[511]             ' Info available for this entry, display it
	SRCFILE "MiNTY.bas",511
	;[512]             GOSUB DISP_INFO
	SRCFILE "MiNTY.bas",512
	CALL label_DISP_INFO
	;[513] 
	SRCFILE "MiNTY.bas",513
	;[514] I_LOOP:
	SRCFILE "MiNTY.bas",514
	; I_LOOP
label_I_LOOP:	;[515]             ' Update animation frame
	SRCFILE "MiNTY.bas",515
	;[516]             IF FRAME%8 = 0 THEN
	SRCFILE "MiNTY.bas",516
	MVI _frame,R0
	ANDI #7,R0
	BNE T84
	;[517]                 WaveFrame = (WaveFrame+1)%4
	SRCFILE "MiNTY.bas",517
	MVI var_WAVEFRAME,R0
	INCR R0
	ANDI #3,R0
	MVO R0,var_WAVEFRAME
	;[518]                 DEFINE 6,1,VARPTR Title_wave(WaveFrame * 4)
	SRCFILE "MiNTY.bas",518
	MVII #6,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_TITLE_WAVE,R0
	MVI var_WAVEFRAME,R1
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[519]             END IF
	SRCFILE "MiNTY.bas",519
T84:
	;[520]             WAIT           
	SRCFILE "MiNTY.bas",520
	CALL _wait
	;[521]             IF Debounce>0 THEN 
	SRCFILE "MiNTY.bas",521
	MVI var_DEBOUNCE,R0
	CMPI #0,R0
	BLE T85
	;[522]                 Debounce = Debounce-1
	SRCFILE "MiNTY.bas",522
	DECR R0
	MVO R0,var_DEBOUNCE
	;[523]                 GOTO I_LOOP
	SRCFILE "MiNTY.bas",523
	B label_I_LOOP
	;[524]             ELSE
	SRCFILE "MiNTY.bas",524
	B T86
T85:
	;[525]                 GOSUB GetAction
	SRCFILE "MiNTY.bas",525
	CALL label_GETACTION
	;[526]                 ON Action GOTO I_NONE,I_NONE,I_UP,I_DOWN,I_NONE,I_NONE,I_EXIT,I_DISPHELP,I_NONE,I_NONE
	SRCFILE "MiNTY.bas",526
	MVI var_ACTION,R1
	CMPI #10,R1
	BC T88
	ADDI #T87,R1
	MVI@ R1,PC
T87:
	DECLE label_I_NONE
	DECLE label_I_NONE
	DECLE label_I_UP
	DECLE label_I_DOWN
	DECLE label_I_NONE
	DECLE label_I_NONE
	DECLE label_I_EXIT
	DECLE label_I_DISPHELP
	DECLE label_I_NONE
	DECLE label_I_NONE
T88:
	;[527] I_DOWN:
	SRCFILE "MiNTY.bas",527
	; I_DOWN
label_I_DOWN:	;[528]                 ' Display next info page
	SRCFILE "MiNTY.bas",528
	;[529]                 PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",529
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[530]                 Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",530
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[531]                 PI_CMD(CMD_NEXTINFO)
	SRCFILE "MiNTY.bas",531
	MVII #8,R0
	MVO R0,34953
	;[532]                 GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",532
	CALL label_WAIT_CARD_ANSWER
	;[533]                 GOSUB DISP_INFO
	SRCFILE "MiNTY.bas",533
	CALL label_DISP_INFO
	;[534]                 GOTO I_LOOP
	SRCFILE "MiNTY.bas",534
	B label_I_LOOP
	;[535] I_UP:
	SRCFILE "MiNTY.bas",535
	; I_UP
label_I_UP:	;[536]                 PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",536
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[537]                 Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",537
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[538]                 PI_CMD(CMD_PREVINFO)
	SRCFILE "MiNTY.bas",538
	MVII #9,R0
	MVO R0,34953
	;[539]                 GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",539
	CALL label_WAIT_CARD_ANSWER
	;[540]                 GOSUB DISP_INFO
	SRCFILE "MiNTY.bas",540
	CALL label_DISP_INFO
	;[541]                 GOTO I_LOOP
	SRCFILE "MiNTY.bas",541
	B label_I_LOOP
	;[542] I_DISPHELP:
	SRCFILE "MiNTY.bas",542
	; I_DISPHELP
label_I_DISPHELP:	;[543]                 GOSUB INFO_HELP_SCREEN
	SRCFILE "MiNTY.bas",543
	CALL label_INFO_HELP_SCREEN
	;[544]                 GOSUB DISP_INFO
	SRCFILE "MiNTY.bas",544
	CALL label_DISP_INFO
	;[545]                 GOTO I_LOOP
	SRCFILE "MiNTY.bas",545
	B label_I_LOOP
	;[546] I_NONE:
	SRCFILE "MiNTY.bas",546
	; I_NONE
label_I_NONE:	;[547]                 GOTO I_LOOP
	SRCFILE "MiNTY.bas",547
	B label_I_LOOP
	;[548] I_EXIT:
	SRCFILE "MiNTY.bas",548
	; I_EXIT
label_I_EXIT:	;[549]             END IF
	SRCFILE "MiNTY.bas",549
T86:
	;[550]         END IF
	SRCFILE "MiNTY.bas",550
T83:
	;[551]     END IF
	SRCFILE "MiNTY.bas",551
T82:
	;[552]     Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",552
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[553]     END
	SRCFILE "MiNTY.bas",553
	RETURN
	ENDP
	;[554] 
	SRCFILE "MiNTY.bas",554
	;[555] SELECT_ENTRY: PROCEDURE
	SRCFILE "MiNTY.bas",555
	; SELECT_ENTRY
label_SELECT_ENTRY:	PROC
	BEGIN
	;[556]     IF #f_from < #f_to THEN
	SRCFILE "MiNTY.bas",556
	MVI var_&F_FROM,R0
	CMP var_&F_TO,R0
	BGE T89
	;[557]         PI_SELECTENTRY(Selected_Entry)
	SRCFILE "MiNTY.bas",557
	MVI var_SELECTED_ENTRY,R0
	INCR R0
	MVO R0,34969
	;[558]         PI_CMD(CMD_RUNFILE)
	SRCFILE "MiNTY.bas",558
	MVII #2,R0
	MVO R0,34953
	;[559]         IF PI_GET_FTYPE(Selected_Entry) = TYPE_DIR THEN 
	SRCFILE "MiNTY.bas",559
	MVI var_SELECTED_ENTRY,R1
	ADDI #36864,R1
	MVI@ R1,R0
	CMPI #1,R0
	BNE T90
	;[560]             GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",560
	CALL label_WAIT_CARD_ANSWER
	;[561]             Selected_Entry = 0
	SRCFILE "MiNTY.bas",561
	CLRR R0
	MVO R0,var_SELECTED_ENTRY
	;[562]         ELSE
	SRCFILE "MiNTY.bas",562
	B T91
T90:
	;[563]             ' RUN GAME
	SRCFILE "MiNTY.bas",563
	;[564]             GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",564
	CALL label_WAIT_CARD_ANSWER
	;[565]             
	SRCFILE "MiNTY.bas",565
	;[566]             ' If error display error message and wait for user to press clear
	SRCFILE "MiNTY.bas",566
	;[567]             IF PI_GET_ERROR <> ERR_NO_ERROR THEN
	SRCFILE "MiNTY.bas",567
	MVI 34954,R0
	TSTR R0
	BEQ T92
	;[568]                 GOSUB UNSELECT_ENTRY
	SRCFILE "MiNTY.bas",568
	CALL label_UNSELECT_ENTRY
	;[569]                 PRINT AT SCREENPOS(0,4)  COLOR CS_RED, "                   "
	SRCFILE "MiNTY.bas",569
	MVII #592,R0
	MVO R0,_screen
	MVII #2,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO R4,_screen
	;[570]                 PRINT AT SCREENPOS(0,6)  COLOR CS_RED, "                   "
	SRCFILE "MiNTY.bas",570
	MVII #632,R0
	MVO R0,_screen
	MVII #2,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO R4,_screen
	;[571]                 PRINT AT SCREENPOS(0,10) COLOR CS_RED, "                   "
	SRCFILE "MiNTY.bas",571
	MVII #712,R0
	MVO R0,_screen
	MVII #2,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO R4,_screen
	;[572]                 PRINT AT SCREENPOS(0,11) COLOR CS_RED, " <CLEAR> to return "
	SRCFILE "MiNTY.bas",572
	MVII #732,R0
	MVO R0,_screen
	MVII #2,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #504,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #32,R0
	MVO@ R0,R4
	XORI #152,R0
	MVO@ R0,R4
	XORI #352,R0
	MVO@ R0,R4
	XORI #240,R0
	MVO@ R0,R4
	XORI #672,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #656,R0
	MVO@ R0,R4
	XORI #184,R0
	MVO@ R0,R4
	XORI #136,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	XORI #56,R0
	MVO@ R0,R4
	XORI #224,R0
	MVO@ R0,R4
	XORI #624,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[573]                 IF PI_GET_ERROR = ERR_FILE_TO_BIG THEN 
	SRCFILE "MiNTY.bas",573
	MVI 34954,R0
	CMPI #2,R0
	BNE T93
	;[574]                     PRINT AT SCREENPOS(0,5)  COLOR CS_RED, "   File too big!   "
	SRCFILE "MiNTY.bas",574
	MVII #612,R0
	MVO R0,_screen
	MVII #2,R0
	MVO R0,_color
	MVI _screen,R4
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #304,R0
	MVO@ R0,R4
	XORI #888,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #552,R0
	MVO@ R0,R4
	XORI #672,R0
	MVO@ R0,R4
	XORI #216,R0
	MVO@ R0,R4
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #528,R0
	MVO@ R0,R4
	XORI #88,R0
	MVO@ R0,R4
	XORI #112,R0
	MVO@ R0,R4
	XORI #560,R0
	MVO@ R0,R4
	XORI #8,R0
	MVO@ R0,R4
	MVO@ R0,R4
	MVO@ R0,R4
	NOP
	MVO R4,_screen
	;[575]                 ELSE
	SRCFILE "MiNTY.bas",575
	B T94
T93:
	;[576]                     PRINT AT SCREENPOS(0,5)  COLOR CS_RED, "Couldn't open file!"
	SRCFILE "MiNTY.bas",576
	MVII #612,R0
	MVO R0,_screen
	MVII #2,R0
	MVO R0,_color
	MVI _screen,R4
	MVII #280,R0
	XOR _color,R0
	MVO@ R0,R4
	XORI #864,R0
	MVO@ R0,R4
	XORI #208,R0
	MVO@ R0,R4
	XORI #200,R0
	MVO@ R0,R4
	XORI #64,R0
	MVO@ R0,R4
	XORI #80,R0
	MVO@ R0,R4
	XORI #584,R0
	MVO@ R0,R4
	XORI #664,R0
	MVO@ R0,R4
	XORI #672,R0
	MVO@ R0,R4
	XORI #632,R0
	MVO@ R0,R4
	XORI #248,R0
	MVO@ R0,R4
	XORI #168,R0
	MVO@ R0,R4
	XORI #88,R0
	MVO@ R0,R4
	XORI #624,R0
	MVO@ R0,R4
	XORI #560,R0
	MVO@ R0,R4
	XORI #120,R0
	MVO@ R0,R4
	XORI #40,R0
	MVO@ R0,R4
	XORI #72,R0
	MVO@ R0,R4
	XORI #544,R0
	MVO@ R0,R4
	MVO R4,_screen
	;[577]                 END IF
	SRCFILE "MiNTY.bas",577
T94:
	;[578]                 WHILE (CONT <> $88)  'CLEAR
	SRCFILE "MiNTY.bas",578
T95:
	MVI 510,R0
	XOR 511,R0
	CMPI #136,R0
	BEQ T96
	;[579]                     WAIT
	SRCFILE "MiNTY.bas",579
	CALL _wait
	;[580]                 WEND
	SRCFILE "MiNTY.bas",580
	B T95
T96:
	;[581]                 Debounce = DEBOUNCE_DELAY
	SRCFILE "MiNTY.bas",581
	MVII #4,R0
	MVO R0,var_DEBOUNCE
	;[582]             ELSE
	SRCFILE "MiNTY.bas",582
	B T97
T92:
	;[583]                 ' Infinite loop till getting reseted by card
	SRCFILE "MiNTY.bas",583
	;[584]                 ASM InfiniteLoop:
	SRCFILE "MiNTY.bas",584
InfiniteLoop:
	;[585]                 ASM    B InfiniteLoop
	SRCFILE "MiNTY.bas",585
    B InfiniteLoop
	;[586]             END IF
	SRCFILE "MiNTY.bas",586
T97:
	;[587]         END IF
	SRCFILE "MiNTY.bas",587
T91:
	;[588]     END IF
	SRCFILE "MiNTY.bas",588
T89:
	;[589]     END
	SRCFILE "MiNTY.bas",589
	RETURN
	ENDP
	;[590] 
	SRCFILE "MiNTY.bas",590
	;[591] UP_DIRECTORY: PROCEDURE
	SRCFILE "MiNTY.bas",591
	; UP_DIRECTORY
label_UP_DIRECTORY:	PROC
	BEGIN
	;[592]     PI_CMD(CMD_UPDIRECTORY)
	SRCFILE "MiNTY.bas",592
	MVII #5,R0
	MVO R0,34953
	;[593]     PlaySnd(InputSound)
	SRCFILE "MiNTY.bas",593
	MVII #label_INPUTSOUND,R0
	MVO R0,var_&SNDADD
	;[594]     GOSUB WAIT_CARD_ANSWER
	SRCFILE "MiNTY.bas",594
	CALL label_WAIT_CARD_ANSWER
	;[595]     Selected_Entry = PI_GETENTRY
	SRCFILE "MiNTY.bas",595
	MVI 34969,R0
	MVO R0,var_SELECTED_ENTRY
	;[596]     END
	SRCFILE "MiNTY.bas",596
	RETURN
	ENDP
	;[597] 
	SRCFILE "MiNTY.bas",597
	;[598] WAIT_CARD_ANSWER: PROCEDURE
	SRCFILE "MiNTY.bas",598
	; WAIT_CARD_ANSWER
label_WAIT_CARD_ANSWER:	PROC
	BEGIN
	;[599]     I = 0
	SRCFILE "MiNTY.bas",599
	CLRR R0
	MVO R0,var_I
	;[600]     WHILE PI_STATUS = PI_STAT_BUZZY
	SRCFILE "MiNTY.bas",600
T98:
	MVI 33049,R0
	CMPI #1,R0
	BNE T99
	;[601]         DEFINE 63,1,VARPTR In_Progress(I * 4)
	SRCFILE "MiNTY.bas",601
	MVII #63,R0
	MVO R0,_gram_target
	MVII #1,R0
	MVO R0,_gram_total
	MVII #label_IN_PROGRESS,R0
	MVI var_I,R1
	SLL R1,2
	ADDR R1,R0
	MVO R0,_gram_bitmap
	;[602]         WAIT
	SRCFILE "MiNTY.bas",602
	CALL _wait
	;[603]         SPRITE 0, 84 + VISIBLE, 56 + ZOOMY2, SPR63 + SPR_RED
	SRCFILE "MiNTY.bas",603
	MVII #596,R0
	MVO R0,_mobs
	MVII #312,R0
	MVO R0,_mobs+8
	MVII #2554,R0
	MVO R0,_mobs+16
	;[604]         I = (I+1)
	SRCFILE "MiNTY.bas",604
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	;[605]         IF I=20 THEN I=0
	SRCFILE "MiNTY.bas",605
	MVI var_I,R0
	CMPI #20,R0
	BNE T100
	CLRR R0
	MVO R0,var_I
T100:
	;[606]         WAIT
	SRCFILE "MiNTY.bas",606
	CALL _wait
	;[607]     WEND
	SRCFILE "MiNTY.bas",607
	B T98
T99:
	;[608] 	ResetSprite(0)
	SRCFILE "MiNTY.bas",608
	CLRR R0
	MVO R0,_mobs
	MVO R0,_mobs+8
	NOP
	MVO R0,_mobs+16
	;[609]     END
	SRCFILE "MiNTY.bas",609
	RETURN
	ENDP
	;[610] 
	SRCFILE "MiNTY.bas",610
	;[611] UNSELECT_ENTRY:PROCEDURE
	SRCFILE "MiNTY.bas",611
	; UNSELECT_ENTRY
label_UNSELECT_ENTRY:	PROC
	BEGIN
	;[612]     #BACKTAB(41 + Selected_Entry*20) = #BACKTAB(41 + Selected_Entry*20) AND $DFFF
	SRCFILE "MiNTY.bas",612
	MVII #Q2+41,R1
	MVI var_SELECTED_ENTRY,R2
	MULT R2,R4,20
	ADDR R2,R1
	MVI@ R1,R0
	ANDI #57343,R0
	MVII #Q2+41,R1
	MVI var_SELECTED_ENTRY,R2
	MULT R2,R4,20
	ADDR R2,R1
	MVO@ R0,R1
	;[613]     #BACKTAB(41 + Selected_Entry*20 + 18) = #BACKTAB(41 + Selected_Entry*20 + 18) AND $DFFF
	SRCFILE "MiNTY.bas",613
	MVII #Q2+59,R1
	MVI var_SELECTED_ENTRY,R2
	MULT R2,R4,20
	ADDR R2,R1
	MVI@ R1,R0
	ANDI #57343,R0
	MVII #Q2+59,R1
	MVI var_SELECTED_ENTRY,R2
	MULT R2,R4,20
	ADDR R2,R1
	MVO@ R0,R1
	;[614]     END
	SRCFILE "MiNTY.bas",614
	RETURN
	ENDP
	;[615] 
	SRCFILE "MiNTY.bas",615
	;[616] DISPLAY_FILELIST: PROCEDURE
	SRCFILE "MiNTY.bas",616
	; DISPLAY_FILELIST
label_DISPLAY_FILELIST:	PROC
	BEGIN
	;[617]     Max_Entry = #f_to - #f_from
	SRCFILE "MiNTY.bas",617
	MVI var_&F_TO,R0
	SUB var_&F_FROM,R0
	MVO R0,var_MAX_ENTRY
	;[618]     SelEnt_Start = 0
	SRCFILE "MiNTY.bas",618
	CLRR R0
	MVO R0,var_SELENT_START
	;[619]     SelEnt_Length = 0
	SRCFILE "MiNTY.bas",619
	MVO R0,var_SELENT_LENGTH
	;[620] 
	SRCFILE "MiNTY.bas",620
	;[621]     
	SRCFILE "MiNTY.bas",621
	;[622]     IF Max_Entry > 0 THEN
	SRCFILE "MiNTY.bas",622
	MVI var_MAX_ENTRY,R0
	CMPI #0,R0
	BLE T101
	;[623]         Max_Entry = Max_Entry - 1
	SRCFILE "MiNTY.bas",623
	DECR R0
	MVO R0,var_MAX_ENTRY
	;[624]         FOR J=0 TO Max_Entry
	SRCFILE "MiNTY.bas",624
	CLRR R0
	MVO R0,var_J
T102:
	;[625]             ' First icon needs also to change colorstack
	SRCFILE "MiNTY.bas",625
	;[626]             IF J = 0 THEN #tmp = $2000 else #tmp = 0
	SRCFILE "MiNTY.bas",626
	MVI var_J,R0
	TSTR R0
	BNE T103
	MVII #8192,R0
	MVO R0,var_&TMP
	B T104
T103:
	CLRR R0
	MVO R0,var_&TMP
T104:
	;[627]             IF PI_GET_FTYPE(J) = TYPE_DIR THEN
	SRCFILE "MiNTY.bas",627
	MVI var_J,R1
	ADDI #36864,R1
	MVI@ R1,R0
	CMPI #1,R0
	BNE T105
	;[628]                 #Disp_Color = CS_DARKGREEN
	SRCFILE "MiNTY.bas",628
	MVII #4,R0
	MVO R0,var_&DISP_COLOR
	;[629]                 #BACKTAB(J*20 + 40) = BG00 + CS_YELLOW + #tmp
	SRCFILE "MiNTY.bas",629
	MVII #Q2+40,R0
	MVI var_J,R1
	MULT R1,R4,20
	ADDR R1,R0
	MVI var_&TMP,R1
	ADDI #2054,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[630]             ELSE
	SRCFILE "MiNTY.bas",630
	B T106
T105:
	;[631]                 #Disp_Color = CS_TAN
	SRCFILE "MiNTY.bas",631
	MVII #3,R0
	MVO R0,var_&DISP_COLOR
	;[632]                 #BACKTAB(J*20 + 40) = BG01 + CS_CYAN + #tmp
	SRCFILE "MiNTY.bas",632
	MVII #Q2+40,R0
	MVI var_J,R1
	MULT R1,R4,20
	ADDR R1,R0
	MVI var_&TMP,R1
	ADDI #6153,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[633]             END IF
	SRCFILE "MiNTY.bas",633
T106:
	;[634]             IF J = Selected_Entry THEN           
	SRCFILE "MiNTY.bas",634
	MVI var_J,R0
	CMP var_SELECTED_ENTRY,R0
	BNE T107
	;[635]                 FOR I=0 TO 17
	SRCFILE "MiNTY.bas",635
	CLRR R0
	MVO R0,var_I
T108:
	;[636]                     #tmp = PEEK((ADDRESS_flist+I)+FNAME_LENGTH*J)
	SRCFILE "MiNTY.bas",636
	MVI var_I,R1
	ADDI #33151,R1
	MVI var_J,R2
	SLL R2,2
	SLL R2,2
	SLL R2,2
	ADDR R2,R1
	MVI@ R1,R0
	MVO R0,var_&TMP
	;[637]                     IF #tmp = 255 THEN #tmp = 0
	SRCFILE "MiNTY.bas",637
	CMPI #255,R0
	BNE T109
	CLRR R0
	MVO R0,var_&TMP
T109:
	;[638]                     IF I = 0 THEN 
	SRCFILE "MiNTY.bas",638
	MVI var_I,R0
	TSTR R0
	BNE T110
	;[639]                         #BACKTAB(41 + J*20 + I) = ASCII_table(#tmp) + CS_BLACK + $2000
	SRCFILE "MiNTY.bas",639
	MVII #Q2,R0
	MVI var_J,R1
	MULT R1,R4,20
	ADDI #41,R1
	ADD var_I,R1
	ADDR R1,R0
	MVII #label_ASCII_TABLE,R3
	ADD var_&TMP,R3
	MVI@ R3,R1
	ADDI #8192,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[640]                         #BACKTAB(41 + J*20 + 18) = #BACKTAB(41 + J*20 + 18) + $2000
	SRCFILE "MiNTY.bas",640
	MVII #Q2+59,R1
	MVI var_J,R2
	MULT R2,R4,20
	ADDR R2,R1
	MVI@ R1,R0
	ADDI #8192,R0
	MVII #Q2+59,R1
	MVI var_J,R2
	MULT R2,R4,20
	ADDR R2,R1
	MVO@ R0,R1
	;[641]                     ELSE
	SRCFILE "MiNTY.bas",641
	B T111
T110:
	;[642]                         #BACKTAB(41 + J*20 + I) = ASCII_table(#tmp) + CS_BLACK
	SRCFILE "MiNTY.bas",642
	MVII #Q2,R0
	MVI var_J,R1
	MULT R1,R4,20
	ADDI #41,R1
	ADD var_I,R1
	ADDR R1,R0
	MVII #label_ASCII_TABLE,R3
	ADD var_&TMP,R3
	MVI@ R3,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[643]                     END IF
	SRCFILE "MiNTY.bas",643
T111:
	;[644]                 NEXT I   
	SRCFILE "MiNTY.bas",644
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #17,R0
	BLE T108
	;[645]             ELSE
	SRCFILE "MiNTY.bas",645
	B T112
T107:
	;[646]                 FOR I=0 TO 17
	SRCFILE "MiNTY.bas",646
	CLRR R0
	MVO R0,var_I
T113:
	;[647]                     #tmp = PEEK((ADDRESS_flist+I)+FNAME_LENGTH*J)
	SRCFILE "MiNTY.bas",647
	MVI var_I,R1
	ADDI #33151,R1
	MVI var_J,R2
	SLL R2,2
	SLL R2,2
	SLL R2,2
	ADDR R2,R1
	MVI@ R1,R0
	MVO R0,var_&TMP
	;[648]                     IF #tmp = 255 THEN #tmp = 0
	SRCFILE "MiNTY.bas",648
	CMPI #255,R0
	BNE T114
	CLRR R0
	MVO R0,var_&TMP
T114:
	;[649]                     #BACKTAB(41 + J*20 + I) = ASCII_table(#tmp) + #Disp_Color
	SRCFILE "MiNTY.bas",649
	MVII #Q2,R0
	MVI var_J,R1
	MULT R1,R4,20
	ADDI #41,R1
	ADD var_I,R1
	ADDR R1,R0
	MVII #label_ASCII_TABLE,R3
	ADD var_&TMP,R3
	MVI@ R3,R1
	ADD var_&DISP_COLOR,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[650]                 NEXT I
	SRCFILE "MiNTY.bas",650
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #17,R0
	BLE T113
	;[651]             END IF
	SRCFILE "MiNTY.bas",651
T112:
	;[652]         NEXT J
	SRCFILE "MiNTY.bas",652
	MVI var_J,R0
	INCR R0
	MVO R0,var_J
	CMP var_MAX_ENTRY,R0
	BLE T102
	;[653]         WHILE ((PEEK((ADDRESS_flist+SelEnt_Length)+FNAME_LENGTH*Selected_Entry)<>255) AND (SelEnt_Length<FNAME_LENGTH))
	SRCFILE "MiNTY.bas",653
T115:
	MVI var_SELENT_LENGTH,R1
	ADDI #33151,R1
	MVI var_SELECTED_ENTRY,R2
	SLL R2,2
	SLL R2,2
	SLL R2,2
	ADDR R2,R1
	MVI@ R1,R0
	CMPI #255,R0
	MVII #65535,R0
	BNE T117
	INCR R0
T117:
	MVI var_SELENT_LENGTH,R1
	CMPI #64,R1
	MVII #65535,R1
	BLT T118
	INCR R1
T118:
	ANDR R1,R0
	BEQ T116
	;[654] 			SelEnt_Length = SelEnt_Length + 1 
	SRCFILE "MiNTY.bas",654
	MVI var_SELENT_LENGTH,R0
	INCR R0
	MVO R0,var_SELENT_LENGTH
	;[655] 		WEND
	SRCFILE "MiNTY.bas",655
	B T115
T116:
	;[656] 	ELSE
	SRCFILE "MiNTY.bas",656
	B T119
T101:
	;[657]         ' Change background color
	SRCFILE "MiNTY.bas",657
	;[658]         #BACKTAB(40) = $2000
	SRCFILE "MiNTY.bas",658
	MVII #8192,R0
	MVO R0,Q2+40
	;[659]         IF ((PI_CURRENTDEVICE = DEV_SD) AND (PI_SD_PRESENT = 0)) THEN
	SRCFILE "MiNTY.bas",659
	MVI 33056,R0
	CMPI #1,R0
	MVII #65535,R0
	BEQ T121
	INCR R0
T121:
	MVI 33059,R1
	TSTR R1
	MVII #65535,R1
	BEQ T122
	INCR R1
T122:
	ANDR R1,R0
	BEQ T120
	;[660]             ' No SD Card present => Display <NO SD> in middle of screen
	SRCFILE "MiNTY.bas",660
	;[661]             #BACKTAB(126) = ASCII_table(28)+CS_WHITE
	SRCFILE "MiNTY.bas",661
	MVI label_ASCII_TABLE+28,R0
	ADDI #7,R0
	MVO R0,Q2+126
	;[662]             #BACKTAB(127) = ASCII_table(46)+CS_WHITE
	SRCFILE "MiNTY.bas",662
	MVI label_ASCII_TABLE+46,R0
	ADDI #7,R0
	MVO R0,Q2+127
	;[663]             #BACKTAB(128) = ASCII_table(47)+CS_WHITE
	SRCFILE "MiNTY.bas",663
	MVI label_ASCII_TABLE+47,R0
	ADDI #7,R0
	MVO R0,Q2+128
	;[664]             #BACKTAB(129) = ASCII_table(00)+CS_WHITE
	SRCFILE "MiNTY.bas",664
	MVI label_ASCII_TABLE,R0
	ADDI #7,R0
	MVO R0,Q2+129
	;[665]             #BACKTAB(130) = ASCII_table(51)+CS_WHITE
	SRCFILE "MiNTY.bas",665
	MVI label_ASCII_TABLE+51,R0
	ADDI #7,R0
	MVO R0,Q2+130
	;[666]             #BACKTAB(131) = ASCII_table(36)+CS_WHITE
	SRCFILE "MiNTY.bas",666
	MVI label_ASCII_TABLE+36,R0
	ADDI #7,R0
	MVO R0,Q2+131
	;[667]             #BACKTAB(132) = ASCII_table(30)+CS_WHITE
	SRCFILE "MiNTY.bas",667
	MVI label_ASCII_TABLE+30,R0
	ADDI #7,R0
	MVO R0,Q2+132
	;[668]         ELSE
	SRCFILE "MiNTY.bas",668
	B T123
T120:
	;[669]             ' Empty Directory => Display <EMPTY> in middle of screen
	SRCFILE "MiNTY.bas",669
	;[670]             #BACKTAB(126) = ASCII_table(28)+CS_WHITE
	SRCFILE "MiNTY.bas",670
	MVI label_ASCII_TABLE+28,R0
	ADDI #7,R0
	MVO R0,Q2+126
	;[671]             #BACKTAB(127) = ASCII_table(37)+CS_WHITE
	SRCFILE "MiNTY.bas",671
	MVI label_ASCII_TABLE+37,R0
	ADDI #7,R0
	MVO R0,Q2+127
	;[672]             #BACKTAB(128) = ASCII_table(45)+CS_WHITE
	SRCFILE "MiNTY.bas",672
	MVI label_ASCII_TABLE+45,R0
	ADDI #7,R0
	MVO R0,Q2+128
	;[673]             #BACKTAB(129) = ASCII_table(48)+CS_WHITE
	SRCFILE "MiNTY.bas",673
	MVI label_ASCII_TABLE+48,R0
	ADDI #7,R0
	MVO R0,Q2+129
	;[674]             #BACKTAB(130) = ASCII_table(52)+CS_WHITE
	SRCFILE "MiNTY.bas",674
	MVI label_ASCII_TABLE+52,R0
	ADDI #7,R0
	MVO R0,Q2+130
	;[675]             #BACKTAB(131) = ASCII_table(57)+CS_WHITE
	SRCFILE "MiNTY.bas",675
	MVI label_ASCII_TABLE+57,R0
	ADDI #7,R0
	MVO R0,Q2+131
	;[676]             #BACKTAB(132) = ASCII_table(30)+CS_WHITE
	SRCFILE "MiNTY.bas",676
	MVI label_ASCII_TABLE+30,R0
	ADDI #7,R0
	MVO R0,Q2+132
	;[677]         END IF
	SRCFILE "MiNTY.bas",677
T123:
	;[678]     END IF
	SRCFILE "MiNTY.bas",678
T119:
	;[679]     END
	SRCFILE "MiNTY.bas",679
	RETURN
	ENDP
	;[680] 
	SRCFILE "MiNTY.bas",680
	;[681] DISPLAY_SELECTED_ENTRY: PROCEDURE
	SRCFILE "MiNTY.bas",681
	; DISPLAY_SELECTED_ENTRY
label_DISPLAY_SELECTED_ENTRY:	PROC
	BEGIN
	;[682]     ' Scroll selected entry display if it doesn't fit on screen
	SRCFILE "MiNTY.bas",682
	;[683]     IF SelEnt_Length > 18 THEN
	SRCFILE "MiNTY.bas",683
	MVI var_SELENT_LENGTH,R0
	CMPI #18,R0
	BLE T124
	;[684]         SelEnt_Start = SelEnt_Start + 1
	SRCFILE "MiNTY.bas",684
	MVI var_SELENT_START,R0
	INCR R0
	MVO R0,var_SELENT_START
	;[685]         IF SelEnt_Start > SelEnt_Length THEN SelEnt_Start = 0
	SRCFILE "MiNTY.bas",685
	MVI var_SELENT_START,R0
	CMP var_SELENT_LENGTH,R0
	BLE T125
	CLRR R0
	MVO R0,var_SELENT_START
T125:
	;[686]         FOR I = 0 TO 17
	SRCFILE "MiNTY.bas",686
	CLRR R0
	MVO R0,var_I
T126:
	;[687]             IF I =  0 then #Disp_Color = $2000 ELSE #Disp_Color = $0000
	SRCFILE "MiNTY.bas",687
	MVI var_I,R0
	TSTR R0
	BNE T127
	MVII #8192,R0
	MVO R0,var_&DISP_COLOR
	B T128
T127:
	CLRR R0
	MVO R0,var_&DISP_COLOR
T128:
	;[688]             #tmp = SelEnt_Start + I
	SRCFILE "MiNTY.bas",688
	MVI var_SELENT_START,R0
	ADD var_I,R0
	MVO R0,var_&TMP
	;[689]             IF #tmp = SelEnt_Length THEN
	SRCFILE "MiNTY.bas",689
	CMP var_SELENT_LENGTH,R0
	BNE T129
	;[690]                 #BACKTAB(41 + Selected_Entry*20 + I) = ASCII_table(0) + CS_BLACK + #Disp_Color
	SRCFILE "MiNTY.bas",690
	MVII #Q2,R0
	MVI var_SELECTED_ENTRY,R1
	MULT R1,R4,20
	ADDI #41,R1
	ADD var_I,R1
	ADDR R1,R0
	MVI label_ASCII_TABLE,R1
	ADD var_&DISP_COLOR,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[691]             ELSE
	SRCFILE "MiNTY.bas",691
	B T130
T129:
	;[692]                 IF #tmp > SelEnt_Length THEN #tmp = #tmp - SelEnt_Length -1
	SRCFILE "MiNTY.bas",692
	MVI var_&TMP,R0
	CMP var_SELENT_LENGTH,R0
	BLE T131
	SUB var_SELENT_LENGTH,R0
	DECR R0
	MVO R0,var_&TMP
T131:
	;[693]                 #tmp = PEEK((ADDRESS_flist+#tmp)+FNAME_LENGTH*Selected_Entry)
	SRCFILE "MiNTY.bas",693
	MVI var_&TMP,R1
	ADDI #33151,R1
	MVI var_SELECTED_ENTRY,R2
	SLL R2,2
	SLL R2,2
	SLL R2,2
	ADDR R2,R1
	MVI@ R1,R0
	MVO R0,var_&TMP
	;[694]                 #BACKTAB(41 + Selected_Entry*20 + I) = ASCII_table(#tmp) + CS_BLACK + #Disp_Color
	SRCFILE "MiNTY.bas",694
	MVII #Q2,R0
	MVI var_SELECTED_ENTRY,R1
	MULT R1,R4,20
	ADDI #41,R1
	ADD var_I,R1
	ADDR R1,R0
	MVII #label_ASCII_TABLE,R3
	ADD var_&TMP,R3
	MVI@ R3,R1
	ADD var_&DISP_COLOR,R1
	MOVR R0,R4
	MVO@ R1,R4
	;[695]             END IF
	SRCFILE "MiNTY.bas",695
T130:
	;[696]         NEXT I
	SRCFILE "MiNTY.bas",696
	MVI var_I,R0
	INCR R0
	MVO R0,var_I
	CMPI #17,R0
	BLE T126
	;[697]     END IF
	SRCFILE "MiNTY.bas",697
T124:
	;[698]     END
	SRCFILE "MiNTY.bas",698
	RETURN
	ENDP
	;[699] 
	SRCFILE "MiNTY.bas",699
	;[700] DISPLAY_SLIDER: PROCEDURE
	SRCFILE "MiNTY.bas",700
	; DISPLAY_SLIDER
label_DISPLAY_SLIDER:	PROC
	BEGIN
	;[701]     IF #f_from < #f_to THEN ' Not an Empty list
	SRCFILE "MiNTY.bas",701
	MVI var_&F_FROM,R0
	CMP var_&F_TO,R0
	BGE T132
	;[702]         I = ((79 * #f_from) / #f_total)
	SRCFILE "MiNTY.bas",702
	MULT R0,R4,79
	MVI var_&F_TOTAL,R4
	MOVR R0,R5
	TSTR R4
	BEQ T133
	MVII #65535,R0
T134:
	INCR R0
	SUBR R4,R5
	BC T134
T133:
	MVO R0,var_I
	;[703]         J = ((79 * #f_to)   / #f_total)
	SRCFILE "MiNTY.bas",703
	MVI var_&F_TO,R0
	MULT R0,R4,79
	MVI var_&F_TOTAL,R4
	MOVR R0,R5
	TSTR R4
	BEQ T135
	MVII #65535,R0
T136:
	INCR R0
	SUBR R4,R5
	BC T136
T135:
	MVO R0,var_J
	;[704]         IF I > 71   THEN I = 71
	SRCFILE "MiNTY.bas",704
	MVI var_I,R0
	CMPI #71,R0
	BLE T137
	MVII #71,R0
	MVO R0,var_I
T137:
	;[705]         IF J < I+8  THEN J = I+8
	SRCFILE "MiNTY.bas",705
	MVI var_J,R0
	MVI var_I,R1
	ADDI #8,R1
	CMPR R1,R0
	BGE T138
	MVI var_I,R0
	ADDI #8,R0
	MVO R0,var_J
T138:
	;[706]         K = J-I
	SRCFILE "MiNTY.bas",706
	MVI var_J,R0
	SUB var_I,R0
	MVO R0,var_K
	;[707] 
	SRCFILE "MiNTY.bas",707
	;[708]         IF K > 64 THEN
	SRCFILE "MiNTY.bas",708
	MVI var_K,R0
	CMPI #64,R0
	BLE T139
	;[709]             SPRITE 3, 160 + VISIBLE, 24      + I + ZOOMY8 + DOUBLEY, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",709
	MVII #672,R0
	MVO R0,_mobs+3
	MVI var_I,R0
	ADDI #920,R0
	MVO R0,_mobs+11
	MVII #6160,R0
	MVO R0,_mobs+19
	;[710]             SPRITE 2, 160 + VISIBLE, 24 - 64 + J + ZOOMY8 + DOUBLEY, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",710
	MVII #672,R0
	MVO R0,_mobs+2
	MVI var_J,R0
	ADDI #856,R0
	MVO R0,_mobs+10
	MVII #6160,R0
	MVO R0,_mobs+18
	;[711]         ELSEIF K > 32 THEN
	SRCFILE "MiNTY.bas",711
	B T140
T139:
	MVI var_K,R0
	CMPI #32,R0
	BLE T141
	;[712]             SPRITE 3, 160 + VISIBLE, 24       + I + ZOOMY8, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",712
	MVII #672,R0
	MVO R0,_mobs+3
	MVI var_I,R0
	ADDI #792,R0
	MVO R0,_mobs+11
	MVII #6160,R0
	MVO R0,_mobs+19
	;[713]             SPRITE 2, 160 + VISIBLE, 24  - 32 + J + ZOOMY8, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",713
	MVII #672,R0
	MVO R0,_mobs+2
	MVI var_J,R0
	ADDI #760,R0
	MVO R0,_mobs+10
	MVII #6160,R0
	MVO R0,_mobs+18
	;[714]         ELSEIF K > 16 THEN
	SRCFILE "MiNTY.bas",714
	B T140
T141:
	MVI var_K,R0
	CMPI #16,R0
	BLE T142
	;[715]             SPRITE 3, 160 + VISIBLE, 24      + I + ZOOMY4, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",715
	MVII #672,R0
	MVO R0,_mobs+3
	MVI var_I,R0
	ADDI #536,R0
	MVO R0,_mobs+11
	MVII #6160,R0
	MVO R0,_mobs+19
	;[716]             SPRITE 2, 160 + VISIBLE, 24 - 16 + J + ZOOMY4, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",716
	MVII #672,R0
	MVO R0,_mobs+2
	MVI var_J,R0
	ADDI #520,R0
	MVO R0,_mobs+10
	MVII #6160,R0
	MVO R0,_mobs+18
	;[717]         ELSE
	SRCFILE "MiNTY.bas",717
	B T140
T142:
	;[718]             SPRITE 3, 160 + VISIBLE, 24     + I + ZOOMY2, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",718
	MVII #672,R0
	MVO R0,_mobs+3
	MVI var_I,R0
	ADDI #280,R0
	MVO R0,_mobs+11
	MVII #6160,R0
	MVO R0,_mobs+19
	;[719]             SPRITE 2, 160 + VISIBLE, 24 - 8 + J + ZOOMY2, SPR02 + SPR_GREY
	SRCFILE "MiNTY.bas",719
	MVII #672,R0
	MVO R0,_mobs+2
	MVI var_J,R0
	ADDI #272,R0
	MVO R0,_mobs+10
	MVII #6160,R0
	MVO R0,_mobs+18
	;[720]         END IF
	SRCFILE "MiNTY.bas",720
T140:
	;[721] 
	SRCFILE "MiNTY.bas",721
	;[722]         SPRITE 1, 160 + VISIBLE, 24 - 4 + (I+J) / 2 + ZOOMY2,  $20E8 'Using "=" character from GROM
	SRCFILE "MiNTY.bas",722
	MVII #672,R0
	MVO R0,_mobs+1
	MVI var_I,R0
	ADD var_J,R0
	SLR R0,1
	ADDI #276,R0
	MVO R0,_mobs+9
	MVII #8424,R0
	MVO R0,_mobs+17
	;[723]     ELSE
	SRCFILE "MiNTY.bas",723
	B T143
T132:
	;[724]         ' Empty list => Display empty slider
	SRCFILE "MiNTY.bas",724
	;[725]         ResetSprite(1)
	SRCFILE "MiNTY.bas",725
	CLRR R0
	MVO R0,_mobs+1
	MVO R0,_mobs+9
	NOP
	MVO R0,_mobs+17
	;[726]         ResetSprite(2)
	SRCFILE "MiNTY.bas",726
	MVO R0,_mobs+2
	NOP
	MVO R0,_mobs+10
	MVO R0,_mobs+18
	;[727]         ResetSprite(3)
	SRCFILE "MiNTY.bas",727
	NOP
	MVO R0,_mobs+3
	MVO R0,_mobs+11
	NOP
	MVO R0,_mobs+19
	;[728]     END IF
	SRCFILE "MiNTY.bas",728
T143:
	;[729] 
	SRCFILE "MiNTY.bas",729
	;[730]     FOR I=59 TO 219 STEP 20:#BACKTAB(I)=$0827:NEXT I
	SRCFILE "MiNTY.bas",730
	MVII #59,R0
	MVO R0,var_I
T144:
	MVII #2087,R0
	MVII #Q2,R3
	ADD var_I,R3
	MVO@ R0,R3
	MVI var_I,R0
	ADDI #20,R0
	MVO R0,var_I
	CMPI #219,R0
	BLE T144
	;[731]     #BACKTAB(239) = $082F
	SRCFILE "MiNTY.bas",731
	MVII #2095,R0
	MVO R0,Q2+239
	;[732]     END
	SRCFILE "MiNTY.bas",732
	RETURN
	ENDP
	;[733] 
	SRCFILE "MiNTY.bas",733
	;[734] DISPLAY_HEADER: PROCEDURE
	SRCFILE "MiNTY.bas",734
	; DISPLAY_HEADER
label_DISPLAY_HEADER:	PROC
	BEGIN
	;[735]     CLS
	SRCFILE "MiNTY.bas",735
	CALL CLRSCR
	;[736]     ResetSprite(1)
	SRCFILE "MiNTY.bas",736
	CLRR R0
	MVO R0,_mobs+1
	MVO R0,_mobs+9
	NOP
	MVO R0,_mobs+17
	;[737]     ResetSprite(2)
	SRCFILE "MiNTY.bas",737
	MVO R0,_mobs+2
	NOP
	MVO R0,_mobs+10
	MVO R0,_mobs+18
	;[738]     ResetSprite(3)
	SRCFILE "MiNTY.bas",738
	NOP
	MVO R0,_mobs+3
	MVO R0,_mobs+11
	NOP
	MVO R0,_mobs+19
	;[739]     SCREEN Title_cards,0,0,8,1,8
	SRCFILE "MiNTY.bas",739
	MVII #label_TITLE_CARDS,R0
	PSHR R0
	MVII #512,R0
	PSHR R0
	MVII #8,R0
	PSHR R0
	MVII #1,R0
	PSHR R0
	MVII #8,R0
	CALL CPYBLK2
	;[740]     SPRITE 4,  8 + VISIBLE + ZOOMX2, 11 , SPR06 + BEHIND + SPR_ORANGE
	SRCFILE "MiNTY.bas",740
	MVII #1544,R0
	MVO R0,_mobs+4
	MVII #11,R0
	MVO R0,_mobs+12
	MVII #14386,R0
	MVO R0,_mobs+20
	;[741]     SPRITE 5, 24 + VISIBLE + ZOOMX2, 11 , SPR06 + BEHIND + SPR_ORANGE
	SRCFILE "MiNTY.bas",741
	MVII #1560,R0
	MVO R0,_mobs+5
	MVII #11,R0
	MVO R0,_mobs+13
	MVII #14386,R0
	MVO R0,_mobs+21
	;[742]     SPRITE 6, 40 + VISIBLE + ZOOMX2, 11 , SPR06 + BEHIND + SPR_ORANGE
	SRCFILE "MiNTY.bas",742
	MVII #1576,R0
	MVO R0,_mobs+6
	MVII #11,R0
	MVO R0,_mobs+14
	MVII #14386,R0
	MVO R0,_mobs+22
	;[743]     SPRITE 7, 56 + VISIBLE + ZOOMX2, 11 , SPR06 + BEHIND + SPR_ORANGE
	SRCFILE "MiNTY.bas",743
	MVII #1592,R0
	MVO R0,_mobs+7
	MVII #11,R0
	MVO R0,_mobs+15
	MVII #14386,R0
	MVO R0,_mobs+23
	;[744]     WaveFrame = 0
	SRCFILE "MiNTY.bas",744
	CLRR R0
	MVO R0,var_WAVEFRAME
	;[745]     END
	SRCFILE "MiNTY.bas",745
	RETURN
	ENDP
	;[746] 
	SRCFILE "MiNTY.bas",746
	;[747] 'test_init: PROCEDURE
	SRCFILE "MiNTY.bas",747
	;[748] '    K = 0
	SRCFILE "MiNTY.bas",748
	;[749] '    
	SRCFILE "MiNTY.bas",749
	;[750] '    FOR J=0 TO 9
	SRCFILE "MiNTY.bas",750
	;[751] '        POKE(ADDRESS_ftype+K),TYPE_FILE
	SRCFILE "MiNTY.bas",751
	;[752] '        FOR I = 0 TO FNAME_LENGTH-4*J
	SRCFILE "MiNTY.bas",752
	;[753] '            POKE(ADDRESS_flist+I + FNAME_LENGTH*J),K+16
	SRCFILE "MiNTY.bas",753
	;[754] '            K = K+1
	SRCFILE "MiNTY.bas",754
	;[755] '            IF K = 10 THEN K = 0
	SRCFILE "MiNTY.bas",755
	;[756] '        NEXT I
	SRCFILE "MiNTY.bas",756
	;[757] '        POKE(ADDRESS_flist+I + FNAME_LENGTH*J),255
	SRCFILE "MiNTY.bas",757
	;[758] '    NEXT J
	SRCFILE "MiNTY.bas",758
	;[759] '
	SRCFILE "MiNTY.bas",759
	;[760] '    POKE(ADDRESS_ftype+0),TYPE_DIR
	SRCFILE "MiNTY.bas",760
	;[761] '    POKE(ADDRESS_ftype+1),TYPE_DIR
	SRCFILE "MiNTY.bas",761
	;[762] '    POKE(ADDRESS_ftype+2),TYPE_DIR
	SRCFILE "MiNTY.bas",762
	;[763] '
	SRCFILE "MiNTY.bas",763
	;[764] '    POKE(ADDRESS_path+0), 15
	SRCFILE "MiNTY.bas",764
	;[765] '    POKE(ADDRESS_path+1), 51
	SRCFILE "MiNTY.bas",765
	;[766] '    POKE(ADDRESS_path+2), 36
	SRCFILE "MiNTY.bas",766
	;[767] '    POKE(ADDRESS_path+3), 15
	SRCFILE "MiNTY.bas",767
	;[768] '    POKE(ADDRESS_path+4), 36
	SRCFILE "MiNTY.bas",768
	;[769] '    POKE(ADDRESS_path+5), 41
	SRCFILE "MiNTY.bas",769
	;[770] '    POKE(ADDRESS_path+6), 50
	SRCFILE "MiNTY.bas",770
	;[771] '    POKE(ADDRESS_path+7), 17
	SRCFILE "MiNTY.bas",771
	;[772] '    POKE(ADDRESS_path+8), 15
	SRCFILE "MiNTY.bas",772
	;[773] '    POKE(ADDRESS_path+9), 36
	SRCFILE "MiNTY.bas",773
	;[774] '    POKE(ADDRESS_path+10),41
	SRCFILE "MiNTY.bas",774
	;[775] '    POKE(ADDRESS_path+11),50
	SRCFILE "MiNTY.bas",775
	;[776] '    POKE(ADDRESS_path+12),18
	SRCFILE "MiNTY.bas",776
	;[777] '    
	SRCFILE "MiNTY.bas",777
	;[778] '    POKE(ADDRESS_ffrom),0
	SRCFILE "MiNTY.bas",778
	;[779] '    POKE(ADDRESS_ffrom+1),0
	SRCFILE "MiNTY.bas",779
	;[780] '    POKE(ADDRESS_fto),0
	SRCFILE "MiNTY.bas",780
	;[781] '    POKE(ADDRESS_fto+1),10
	SRCFILE "MiNTY.bas",781
	;[782] '    POKE(ADDRESS_ftotal),0
	SRCFILE "MiNTY.bas",782
	;[783] '    POKE(ADDRESS_ftotal+1),32
	SRCFILE "MiNTY.bas",783
	;[784] '
	SRCFILE "MiNTY.bas",784
	;[785] '    FOR J=0 TO 9
	SRCFILE "MiNTY.bas",785
	;[786] '        FOR I = 0 TO INFO_LENGTH - 1
	SRCFILE "MiNTY.bas",786
	;[787] '            POKE(ADDRESS_INFO_PAGE + I + J * INFO_LENGTH),41
	SRCFILE "MiNTY.bas",787
	;[788] '        NEXT I
	SRCFILE "MiNTY.bas",788
	;[789] '    NEXT J
	SRCFILE "MiNTY.bas",789
	;[790] '	POKE (ADDRESS_INFO_DISP),0
	SRCFILE "MiNTY.bas",790
	;[791] '	POKE (ADDRESS_INFO_NUM) ,9
	SRCFILE "MiNTY.bas",791
	;[792] '
	SRCFILE "MiNTY.bas",792
	;[793] '    END
	SRCFILE "MiNTY.bas",793
	;[794] 
	SRCFILE "MiNTY.bas",794
	;[795] '
	SRCFILE "MiNTY.bas",795
	;[796] ' DATA
	SRCFILE "MiNTY.bas",796
	;[797] '
	SRCFILE "MiNTY.bas",797
	;[798]     INCLUDE "Minty_logo.bas"
	SRCFILE "MiNTY.bas",798
	;FILE Minty_logo.bas
	;[1] 	REM IntyColor v1.4.0 May/14/2025
	SRCFILE "Minty_logo.bas",1
	;[2] 	REM Command: "C:\Data\Intellivision\IntyBASIC SDK-v1.5.0\bin\intycolor.exe" -b -n -s0202 .\Minty_Logo.png ..\Minty_logo.bas 
	SRCFILE "Minty_logo.bas",2
	;[3] 	REM Created: Mon May 18 15:52:47 2026
	SRCFILE "Minty_logo.bas",3
	;[4] 
	SRCFILE "Minty_logo.bas",4
	;[5] 	' 48 bitmaps
	SRCFILE "Minty_logo.bas",5
	;[6] screen_bitmaps_0:
	SRCFILE "Minty_logo.bas",6
	; SCREEN_BITMAPS_0
label_SCREEN_BITMAPS_0:	;[7] 	DATA $0000,$0000,$0000,$0101
	SRCFILE "Minty_logo.bas",7
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 257
	;[8] 	DATA $0000,$0000,$0700,$F7F7
	SRCFILE "Minty_logo.bas",8
	DECLE 0
	DECLE 0
	DECLE 1792
	DECLE 63479
	;[9] 	DATA $0000,$0000,$FF3F,$FFFF
	SRCFILE "Minty_logo.bas",9
	DECLE 0
	DECLE 0
	DECLE 65343
	DECLE 65535
	;[10] 	DATA $0000,$FF03,$F7F7,$03F3
	SRCFILE "Minty_logo.bas",10
	DECLE 0
	DECLE 65283
	DECLE 63479
	DECLE 1011
	;[11] 	DATA $0700,$C7C7,$E7C7,$EFEF
	SRCFILE "Minty_logo.bas",11
	DECLE 1792
	DECLE 51143
	DECLE 59335
	DECLE 61423
	;[12] 	DATA $C000,$C0C0,$8080,$0000
	SRCFILE "Minty_logo.bas",12
	DECLE 49152
	DECLE 49344
	DECLE 32896
	DECLE 0
	;[13] 	DATA $0000,$0000,$0F07,$0F0F
	SRCFILE "Minty_logo.bas",13
	DECLE 0
	DECLE 0
	DECLE 3847
	DECLE 3855
	;[14] 	DATA $0000,$0703,$C787,$FFFF
	SRCFILE "Minty_logo.bas",14
	DECLE 0
	DECLE 1795
	DECLE 51079
	DECLE 65535
	;[15] 	DATA $0F07,$C7CF,$E7E0,$E7E7
	SRCFILE "Minty_logo.bas",15
	DECLE 3847
	DECLE 51151
	DECLE 59360
	DECLE 59367
	;[16] 	DATA $8F0F,$078F,$C707,$C7C7
	SRCFILE "Minty_logo.bas",16
	DECLE 36623
	DECLE 1935
	DECLE 50951
	DECLE 51143
	;[17] 	DATA $C1C1,$F8E1,$FEFC,$DFFF
	SRCFILE "Minty_logo.bas",17
	DECLE 49601
	DECLE 63713
	DECLE 65276
	DECLE 57343
	;[18] 	DATA $F0F7,$F8F8,$F8F8,$F8F8
	SRCFILE "Minty_logo.bas",18
	DECLE 61687
	DECLE 63736
	DECLE 63736
	DECLE 63736
	;[19] 	DATA $3EFE,$1F1F,$1F1F,$1F1F
	SRCFILE "Minty_logo.bas",19
	DECLE 16126
	DECLE 7967
	DECLE 7967
	DECLE 7967
	;[20] 	DATA $0001,$0000,$0000,$8000
	SRCFILE "Minty_logo.bas",20
	DECLE 1
	DECLE 0
	DECLE 0
	DECLE 32768
	;[21] 	DATA $7FFF,$3E7E,$3E3E,$1F3F
	SRCFILE "Minty_logo.bas",21
	DECLE 32767
	DECLE 15998
	DECLE 15934
	DECLE 7999
	;[22] 	DATA $0707,$0707,$0303,$0303
	SRCFILE "Minty_logo.bas",22
	DECLE 1799
	DECLE 1799
	DECLE 771
	DECLE 771
	;[23] screen_bitmaps_1:
	SRCFILE "Minty_logo.bas",23
	; SCREEN_BITMAPS_1
label_SCREEN_BITMAPS_1:	;[24] 	DATA $FFFF,$EDFD,$E1E1,$E1E1
	SRCFILE "Minty_logo.bas",24
	DECLE 65535
	DECLE 60925
	DECLE 57825
	DECLE 57825
	;[25] 	DATA $F7E7,$F3F3,$F3F3,$F3F3
	SRCFILE "Minty_logo.bas",25
	DECLE 63463
	DECLE 62451
	DECLE 62451
	DECLE 62451
	;[26] 	DATA $C7C7,$E3E3,$E3E3,$E3E3
	SRCFILE "Minty_logo.bas",26
	DECLE 51143
	DECLE 58339
	DECLE 58339
	DECLE 58339
	;[27] 	DATA $E3CF,$E0E3,$E0E0,$80E0
	SRCFILE "Minty_logo.bas",27
	DECLE 58319
	DECLE 57571
	DECLE 57568
	DECLE 32992
	;[28] 	DATA $FCFC,$FCFC,$787C,$0000
	SRCFILE "Minty_logo.bas",28
	DECLE 64764
	DECLE 64764
	DECLE 30844
	DECLE 0
	;[29] 	DATA $0F0F,$0F0F,$0000,$0000
	SRCFILE "Minty_logo.bas",29
	DECLE 3855
	DECLE 3855
	DECLE 0
	DECLE 0
	;[30] 	DATA $8080,$8080,$0000,$0000
	SRCFILE "Minty_logo.bas",30
	DECLE 32896
	DECLE 32896
	DECLE 0
	DECLE 0
	;[31] 	DATA $1C1F,$0000,$0000,$0000
	SRCFILE "Minty_logo.bas",31
	DECLE 7199
	DECLE 0
	DECLE 0
	DECLE 0
	;[32] 	DATA $0303,$0101,$0000,$0000
	SRCFILE "Minty_logo.bas",32
	DECLE 771
	DECLE 257
	DECLE 0
	DECLE 0
	;[33] 	DATA $F0F0,$F0F0,$0000,$0000
	SRCFILE "Minty_logo.bas",33
	DECLE 61680
	DECLE 61680
	DECLE 0
	DECLE 0
	;[34] 	DATA $F8F9,$0000,$0000,$0000
	SRCFILE "Minty_logo.bas",34
	DECLE 63737
	DECLE 0
	DECLE 0
	DECLE 0
	;[35] 	DATA $00E0,$0000,$0000,$0000
	SRCFILE "Minty_logo.bas",35
	DECLE 224
	DECLE 0
	DECLE 0
	DECLE 0
	;[36] 	DATA $0000,$0000,$C6F6,$F6C6
	SRCFILE "Minty_logo.bas",36
	DECLE 0
	DECLE 0
	DECLE 50934
	DECLE 63174
	;[37] 	DATA $0000,$0000,$D9F1,$D9D9
	SRCFILE "Minty_logo.bas",37
	DECLE 0
	DECLE 0
	DECLE 55793
	DECLE 55769
	;[38] 	DATA $0000,$0000,$9B9B,$9999
	SRCFILE "Minty_logo.bas",38
	DECLE 0
	DECLE 0
	DECLE 39835
	DECLE 39321
	;[39] 	DATA $0000,$0000,$0606,$AD8C
	SRCFILE "Minty_logo.bas",39
	DECLE 0
	DECLE 0
	DECLE 1542
	DECLE 44428
	;[40] screen_bitmaps_2:
	SRCFILE "Minty_logo.bas",40
	; SCREEN_BITMAPS_2
label_SCREEN_BITMAPS_2:	;[41] 	DATA $0000,$0000,$E3E3,$B3A3
	SRCFILE "Minty_logo.bas",41
	DECLE 0
	DECLE 0
	DECLE 58339
	DECLE 45987
	;[42] 	DATA $0000,$0000,$6CCF,$6E6C
	SRCFILE "Minty_logo.bas",42
	DECLE 0
	DECLE 0
	DECLE 27855
	DECLE 28268
	;[43] 	DATA $070F,$0307,$0103,$0001
	SRCFILE "Minty_logo.bas",43
	DECLE 1807
	DECLE 775
	DECLE 259
	DECLE 1
	;[44] 	DATA $FDFD,$FDFD,$FEFE,$FEFE
	SRCFILE "Minty_logo.bas",44
	DECLE 65021
	DECLE 65021
	DECLE 65278
	DECLE 65278
	;[45] 	DATA $C6C6,$C6C6,$0000,$0000
	SRCFILE "Minty_logo.bas",45
	DECLE 50886
	DECLE 50886
	DECLE 0
	DECLE 0
	;[46] 	DATA $F3F3,$DBDB,$0000,$0000
	SRCFILE "Minty_logo.bas",46
	DECLE 62451
	DECLE 56283
	DECLE 0
	DECLE 0
	;[47] 	DATA $6C6D,$6C6C,$0000,$0000
	SRCFILE "Minty_logo.bas",47
	DECLE 27757
	DECLE 27756
	DECLE 0
	DECLE 0
	;[48] 	DATA $D9AD,$DBDB,$0000,$0000
	SRCFILE "Minty_logo.bas",48
	DECLE 55725
	DECLE 56283
	DECLE 0
	DECLE 0
	;[49] 	DATA $F3B3,$1B1B,$0000,$0000
	SRCFILE "Minty_logo.bas",49
	DECLE 62387
	DECLE 6939
	DECLE 0
	DECLE 0
	;[50] 	DATA $CCCC,$6F6C,$0000,$0000
	SRCFILE "Minty_logo.bas",50
	DECLE 52428
	DECLE 28524
	DECLE 0
	DECLE 0
	;[51] 	DATA $4040,$4040,$8080,$8080
	SRCFILE "Minty_logo.bas",51
	DECLE 16448
	DECLE 16448
	DECLE 32896
	DECLE 32896
	;[52] 	DATA $1F0F,$3F1F,$7F3F,$FF7F
	SRCFILE "Minty_logo.bas",52
	DECLE 7951
	DECLE 16159
	DECLE 32575
	DECLE 65407
	;[53] 	DATA $0100,$0301,$0703,$0F07
	SRCFILE "Minty_logo.bas",53
	DECLE 256
	DECLE 769
	DECLE 1795
	DECLE 3847
	;[54] 	DATA $FFFF,$FFFF,$7F7F,$7F7F
	SRCFILE "Minty_logo.bas",54
	DECLE 65535
	DECLE 65535
	DECLE 32639
	DECLE 32639
	;[55] 	DATA $0000,$0000,$0101,$0101
	SRCFILE "Minty_logo.bas",55
	DECLE 0
	DECLE 0
	DECLE 257
	DECLE 257
	;[56] 	DATA $7FFF,$3F7F,$1F3F,$0F1F
	SRCFILE "Minty_logo.bas",56
	DECLE 32767
	DECLE 16255
	DECLE 7999
	DECLE 3871
	;[57] 
	SRCFILE "Minty_logo.bas",57
	;[58] 	REM 11x7 cards
	SRCFILE "Minty_logo.bas",58
	;[59] screen_cards:
	SRCFILE "Minty_logo.bas",59
	; SCREEN_CARDS
label_SCREEN_CARDS:	;[60] 	DATA $02F8,$02F8,$02F8,$02F8,$0806,$080E,$0816,$081E,$0826,$082E,$02F8
	SRCFILE "Minty_logo.bas",60
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 2054
	DECLE 2062
	DECLE 2070
	DECLE 2078
	DECLE 2086
	DECLE 2094
	DECLE 760
	;[61] 	DATA $0836,$083E,$0846,$084E,$0856,$085E,$0866,$086E,$0876,$02F8,$02F8
	SRCFILE "Minty_logo.bas",61
	DECLE 2102
	DECLE 2110
	DECLE 2118
	DECLE 2126
	DECLE 2134
	DECLE 2142
	DECLE 2150
	DECLE 2158
	DECLE 2166
	DECLE 760
	DECLE 760
	;[62] 	DATA $187A,$1882,$188A,$1892,$189A,$18A2,$18AA,$18B2,$18BA,$02F8,$02F8
	SRCFILE "Minty_logo.bas",62
	DECLE 6266
	DECLE 6274
	DECLE 6282
	DECLE 6290
	DECLE 6298
	DECLE 6306
	DECLE 6314
	DECLE 6322
	DECLE 6330
	DECLE 760
	DECLE 760
	;[63] 	DATA $18C2,$18CA,$18D2,$18DA,$02F8,$02F8,$02F8,$02F8,$02F8,$02F8,$02F8
	SRCFILE "Minty_logo.bas",63
	DECLE 6338
	DECLE 6346
	DECLE 6354
	DECLE 6362
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 760
	;[64] 	DATA $02F8,$2508,$08E7,$08EF,$08F7,$08FF,$0907,$090F,$0500,$2000,$02F8
	SRCFILE "Minty_logo.bas",64
	DECLE 760
	DECLE 9480
	DECLE 2279
	DECLE 2287
	DECLE 2295
	DECLE 2303
	DECLE 2311
	DECLE 2319
	DECLE 1280
	DECLE 8192
	DECLE 760
	;[65] 	DATA $0912,$091A,$2927,$092F,$0937,$093F,$0947,$094F,$0950,$0958,$2000
	SRCFILE "Minty_logo.bas",65
	DECLE 2322
	DECLE 2330
	DECLE 10535
	DECLE 2351
	DECLE 2359
	DECLE 2367
	DECLE 2375
	DECLE 2383
	DECLE 2384
	DECLE 2392
	DECLE 8192
	;[66] 	DATA $0962,$2000,$0968,$2000,$02F8,$02F8,$02F8,$0972,$2000,$0978,$2000
	SRCFILE "Minty_logo.bas",66
	DECLE 2402
	DECLE 8192
	DECLE 2408
	DECLE 8192
	DECLE 760
	DECLE 760
	DECLE 760
	DECLE 2418
	DECLE 8192
	DECLE 2424
	DECLE 8192
	;ENDFILE
	;FILE MiNTY.bas
	;[799]     INCLUDE "text.bas"
	SRCFILE "MiNTY.bas",799
	;FILE text.bas
	;[1] text_bitmaps_0:
	SRCFILE "text.bas",1
	; TEXT_BITMAPS_0
label_TEXT_BITMAPS_0:	;[2] 	DATA $423C,$A199,$99A1,$3C42
	SRCFILE "text.bas",2
	DECLE 16956
	DECLE 41369
	DECLE 39329
	DECLE 15426
	;[3] 	DATA $4930,$0949,$2111,$7849
	SRCFILE "text.bas",3
	DECLE 18736
	DECLE 2377
	DECLE 8465
	DECLE 30793
	;[4] 	DATA $24C3,$2024,$2221,$C724
	SRCFILE "text.bas",4
	DECLE 9411
	DECLE 8228
	DECLE 8737
	DECLE 50980
	;[5] 	DATA $920C,$9C90,$1212,$8C92
	SRCFILE "text.bas",5
	DECLE 37388
	DECLE 40080
	DECLE 4626
	DECLE 35986
	;[6] 	DATA $0100,$0202,$0202,$4001
	SRCFILE "text.bas",6
	DECLE 256
	DECLE 514
	DECLE 514
	DECLE 16385
	;[7] 	DATA $18E8,$0008,$0818,$E110
	SRCFILE "text.bas",7
	DECLE 6376
	DECLE 8
	DECLE 2072
	DECLE 57616
	;[8] 	DATA $2A3E,$082A,$0808,$1C08
	SRCFILE "text.bas",8
	DECLE 10814
	DECLE 2090
	DECLE 2056
	DECLE 7176
	;[9] 	DATA $0000,$6600,$9293,$6792
	SRCFILE "text.bas",9
	DECLE 0
	DECLE 26112
	DECLE 37523
	DECLE 26514
	;[10] 	DATA $1000,$F910,$1212,$1912
	SRCFILE "text.bas",10
	DECLE 4096
	DECLE 63760
	DECLE 4626
	DECLE 6418
	;[11] 	DATA $0000,$9F00,$4949,$9D49
	SRCFILE "text.bas",11
	DECLE 0
	DECLE 40704
	DECLE 18761
	DECLE 40265
	;[12] 	DATA $0000,$1800,$3C24,$9C20
	SRCFILE "text.bas",12
	DECLE 0
	DECLE 6144
	DECLE 15396
	DECLE 39968
	;[13] 	DATA $120C,$1816,$2524,$1D22
	SRCFILE "text.bas",13
	DECLE 4620
	DECLE 6166
	DECLE 9508
	DECLE 7458
	;[14] 	DATA $040E,$0202,$0181,$8301
	SRCFILE "text.bas",14
	DECLE 1038
	DECLE 514
	DECLE 385
	DECLE 33537
	;[15] 	DATA $41E3,$8181,$0101,$8B01
	SRCFILE "text.bas",15
	DECLE 16867
	DECLE 33153
	DECLE 257
	DECLE 35585
	;[16] 	DATA $08F8,$E600,$0A03,$FF0A
	SRCFILE "text.bas",16
	DECLE 2296
	DECLE 58880
	DECLE 2563
	DECLE 65290
	;[17] 	DATA $0818,$CE08,$0909,$1E09
	SRCFILE "text.bas",17
	DECLE 2072
	DECLE 52744
	DECLE 2313
	DECLE 7689
	;[18] 
	SRCFILE "text.bas",18
	;[19] 'text_bitmaps_1:
	SRCFILE "text.bas",19
	;[20] 	DATA $9942,$A1A1,$4299,$003C
	SRCFILE "text.bas",20
	DECLE 39234
	DECLE 41377
	DECLE 17049
	DECLE 60
	;[21] 	DATA $4949,$1109,$4921,$0078
	SRCFILE "text.bas",21
	DECLE 18761
	DECLE 4361
	DECLE 18721
	DECLE 120
	;[22] 	DATA $2424,$2120,$2422,$00C7
	SRCFILE "text.bas",22
	DECLE 9252
	DECLE 8480
	DECLE 9250
	DECLE 199
	;[23] 	DATA $9092,$129C,$9212,$008C
	SRCFILE "text.bas",23
	DECLE 37010
	DECLE 4764
	DECLE 37394
	DECLE 140
	;[24] 	DATA $0201,$0202,$0102,$4040
	SRCFILE "text.bas",24
	DECLE 513
	DECLE 514
	DECLE 258
	DECLE 16448
	;[25] 	DATA $0818,$1800,$1008,$00E1
	SRCFILE "text.bas",25
	DECLE 2072
	DECLE 6144
	DECLE 4104
	DECLE 225
	;[26] 	DATA $2A2A,$0808,$0808,$001C
	SRCFILE "text.bas",26
	DECLE 10794
	DECLE 2056
	DECLE 2056
	DECLE 28
	;[27] 	DATA $0000,$9366,$9292,$0067
	SRCFILE "text.bas",27
	DECLE 0
	DECLE 37734
	DECLE 37522
	DECLE 103
	;[28] 	DATA $1010,$12F9,$1212,$0019
	SRCFILE "text.bas",28
	DECLE 4112
	DECLE 4857
	DECLE 4626
	DECLE 25
	;[29] 	DATA $0000,$499F,$4949,$009D
	SRCFILE "text.bas",29
	DECLE 0
	DECLE 18847
	DECLE 18761
	DECLE 157
	;[30] 	DATA $0000,$2418,$203C,$009C
	SRCFILE "text.bas",30
	DECLE 0
	DECLE 9240
	DECLE 8252
	DECLE 156
	;[31] 	DATA $1612,$2418,$2225,$001D
	SRCFILE "text.bas",31
	DECLE 5650
	DECLE 9240
	DECLE 8741
	DECLE 29
	;[32] 	DATA $0204,$8102,$0101,$0083
	SRCFILE "text.bas",32
	DECLE 516
	DECLE 33026
	DECLE 257
	DECLE 131
	;[33] 	DATA $8141,$0181,$0101,$008B
	SRCFILE "text.bas",33
	DECLE 33089
	DECLE 385
	DECLE 257
	DECLE 139
	;[34] 	DATA $0008,$03E6,$0A0A,$00FF
	SRCFILE "text.bas",34
	DECLE 8
	DECLE 998
	DECLE 2570
	DECLE 255
	;[35] 	DATA $0808,$09CE,$0909,$001E
	SRCFILE "text.bas",35
	DECLE 2056
	DECLE 2510
	DECLE 2313
	DECLE 30
	;[36] 
	SRCFILE "text.bas",36
	;[37] 'text_bitmaps_2:
	SRCFILE "text.bas",37
	;[38] 	DATA $A199,$99A1,$3C42,$0000
	SRCFILE "text.bas",38
	DECLE 41369
	DECLE 39329
	DECLE 15426
	DECLE 0
	;[39] 	DATA $0949,$2111,$7849,$0000
	SRCFILE "text.bas",39
	DECLE 2377
	DECLE 8465
	DECLE 30793
	DECLE 0
	;[40] 	DATA $2024,$2221,$C724,$0000
	SRCFILE "text.bas",40
	DECLE 8228
	DECLE 8737
	DECLE 50980
	DECLE 0
	;[41] 	DATA $9C90,$1212,$8C92,$0000
	SRCFILE "text.bas",41
	DECLE 40080
	DECLE 4626
	DECLE 35986
	DECLE 0
	;[42] 	DATA $0202,$0202,$4001,$0040
	SRCFILE "text.bas",42
	DECLE 514
	DECLE 514
	DECLE 16385
	DECLE 64
	;[43] 	DATA $0008,$0818,$E110,$0000
	SRCFILE "text.bas",43
	DECLE 8
	DECLE 2072
	DECLE 57616
	DECLE 0
	;[44] 	DATA $082A,$0808,$1C08,$0000
	SRCFILE "text.bas",44
	DECLE 2090
	DECLE 2056
	DECLE 7176
	DECLE 0
	;[45] 	DATA $6600,$9293,$6792,$0000
	SRCFILE "text.bas",45
	DECLE 26112
	DECLE 37523
	DECLE 26514
	DECLE 0
	;[46] 	DATA $F910,$1212,$1912,$0000
	SRCFILE "text.bas",46
	DECLE 63760
	DECLE 4626
	DECLE 6418
	DECLE 0
	;[47] 	DATA $9F00,$4949,$9D49,$0000
	SRCFILE "text.bas",47
	DECLE 40704
	DECLE 18761
	DECLE 40265
	DECLE 0
	;[48] 	DATA $1800,$3C24,$9C20,$0000
	SRCFILE "text.bas",48
	DECLE 6144
	DECLE 15396
	DECLE 39968
	DECLE 0
	;[49] 	DATA $1816,$2524,$1D22,$0000
	SRCFILE "text.bas",49
	DECLE 6166
	DECLE 9508
	DECLE 7458
	DECLE 0
	;[50] 	DATA $0202,$0181,$8301,$0000
	SRCFILE "text.bas",50
	DECLE 514
	DECLE 385
	DECLE 33537
	DECLE 0
	;[51] 	DATA $8181,$0101,$8B01,$0000
	SRCFILE "text.bas",51
	DECLE 33153
	DECLE 257
	DECLE 35585
	DECLE 0
	;[52] 	DATA $E600,$0A03,$FF0A,$0000
	SRCFILE "text.bas",52
	DECLE 58880
	DECLE 2563
	DECLE 65290
	DECLE 0
	;[53] 	DATA $CE08,$0909,$1E09,$0000
	SRCFILE "text.bas",53
	DECLE 52744
	DECLE 2313
	DECLE 7689
	DECLE 0
	;[54] 
	SRCFILE "text.bas",54
	;[55] 'text_bitmaps_3:
	SRCFILE "text.bas",55
	;[56] 	DATA $A1A1,$4299,$003C,$0000
	SRCFILE "text.bas",56
	DECLE 41377
	DECLE 17049
	DECLE 60
	DECLE 0
	;[57] 	DATA $1109,$4921,$0078,$3000
	SRCFILE "text.bas",57
	DECLE 4361
	DECLE 18721
	DECLE 120
	DECLE 12288
	;[58] 	DATA $2120,$2422,$00C7,$0000
	SRCFILE "text.bas",58
	DECLE 8480
	DECLE 9250
	DECLE 199
	DECLE 0
	;[59] 	DATA $129C,$9212,$008C,$0000
	SRCFILE "text.bas",59
	DECLE 4764
	DECLE 37394
	DECLE 140
	DECLE 0
	;[60] 	DATA $0202,$0102,$4040,$0C00
	SRCFILE "text.bas",60
	DECLE 514
	DECLE 258
	DECLE 16448
	DECLE 3072
	;[61] 	DATA $1800,$1008,$00E1,$0000
	SRCFILE "text.bas",61
	DECLE 6144
	DECLE 4104
	DECLE 225
	DECLE 0
	;[62] 	DATA $0808,$0808,$001C,$0000
	SRCFILE "text.bas",62
	DECLE 2056
	DECLE 2056
	DECLE 28
	DECLE 0
	;[63] 	DATA $9366,$9292,$0067,$0F00
	SRCFILE "text.bas",63
	DECLE 37734
	DECLE 37522
	DECLE 103
	DECLE 3840
	;[64] 	DATA $12F9,$1212,$0019,$0000
	SRCFILE "text.bas",64
	DECLE 4857
	DECLE 4626
	DECLE 25
	DECLE 0
	;[65] 	DATA $499F,$4949,$009D,$0000
	SRCFILE "text.bas",65
	DECLE 18847
	DECLE 18761
	DECLE 157
	DECLE 0
	;[66] 	DATA $2418,$203C,$009C,$0800
	SRCFILE "text.bas",66
	DECLE 9240
	DECLE 8252
	DECLE 156
	DECLE 2048
	;[67] 	DATA $2418,$2225,$001D,$0000
	SRCFILE "text.bas",67
	DECLE 9240
	DECLE 8741
	DECLE 29
	DECLE 0
	;[68] 	DATA $8102,$0101,$0083,$0000
	SRCFILE "text.bas",68
	DECLE 33026
	DECLE 257
	DECLE 131
	DECLE 0
	;[69] 	DATA $0181,$0101,$008B,$0000
	SRCFILE "text.bas",69
	DECLE 385
	DECLE 257
	DECLE 139
	DECLE 0
	;[70] 	DATA $03E6,$0A0A,$00FF,$6000
	SRCFILE "text.bas",70
	DECLE 998
	DECLE 2570
	DECLE 255
	DECLE 24576
	;[71] 	DATA $09CE,$0909,$001E,$0000
	SRCFILE "text.bas",71
	DECLE 2510
	DECLE 2313
	DECLE 30
	DECLE 0
	;[72] 
	SRCFILE "text.bas",72
	;[73] 'text_bitmaps_4:
	SRCFILE "text.bas",73
	;[74] 	DATA $99A1,$3C42,$0000,$0000
	SRCFILE "text.bas",74
	DECLE 39329
	DECLE 15426
	DECLE 0
	DECLE 0
	;[75] 	DATA $2111,$7849,$0000,$1030
	SRCFILE "text.bas",75
	DECLE 8465
	DECLE 30793
	DECLE 0
	DECLE 4144
	;[76] 	DATA $2221,$C724,$0000,$0000
	SRCFILE "text.bas",76
	DECLE 8737
	DECLE 50980
	DECLE 0
	DECLE 0
	;[77] 	DATA $1212,$8C92,$0000,$0000
	SRCFILE "text.bas",77
	DECLE 4626
	DECLE 35986
	DECLE 0
	DECLE 0
	;[78] 	DATA $0202,$4001,$0040,$040C
	SRCFILE "text.bas",78
	DECLE 514
	DECLE 16385
	DECLE 64
	DECLE 1036
	;[79] 	DATA $0818,$E110,$0000,$0000
	SRCFILE "text.bas",79
	DECLE 2072
	DECLE 57616
	DECLE 0
	DECLE 0
	;[80] 	DATA $0808,$1C08,$0000,$0000
	SRCFILE "text.bas",80
	DECLE 2056
	DECLE 7176
	DECLE 0
	DECLE 0
	;[81] 	DATA $9293,$6792,$0000,$060F
	SRCFILE "text.bas",81
	DECLE 37523
	DECLE 26514
	DECLE 0
	DECLE 1551
	;[82] 	DATA $1212,$1912,$0000,$0000
	SRCFILE "text.bas",82
	DECLE 4626
	DECLE 6418
	DECLE 0
	DECLE 0
	;[83] 	DATA $4949,$9D49,$0000,$4800
	SRCFILE "text.bas",83
	DECLE 18761
	DECLE 40265
	DECLE 0
	DECLE 18432
	;[84] 	DATA $3C24,$9C20,$0000,$0808
	SRCFILE "text.bas",84
	DECLE 15396
	DECLE 39968
	DECLE 0
	DECLE 2056
	;[85] 	DATA $2524,$1D22,$0000,$0000
	SRCFILE "text.bas",85
	DECLE 9508
	DECLE 7458
	DECLE 0
	DECLE 0
	;[86] 	DATA $0181,$8301,$0000,$0000
	SRCFILE "text.bas",86
	DECLE 385
	DECLE 33537
	DECLE 0
	DECLE 0
	;[87] 	DATA $0101,$8B01,$0000,$0000
	SRCFILE "text.bas",87
	DECLE 257
	DECLE 35585
	DECLE 0
	DECLE 0
	;[88] 	DATA $0A03,$FF0A,$0000,$2060
	SRCFILE "text.bas",88
	DECLE 2563
	DECLE 65290
	DECLE 0
	DECLE 8288
	;[89] 	DATA $0909,$1E09,$0000,$0000
	SRCFILE "text.bas",89
	DECLE 2313
	DECLE 7689
	DECLE 0
	DECLE 0
	;[90] 
	SRCFILE "text.bas",90
	;[91] 'text_bitmaps_5:
	SRCFILE "text.bas",91
	;[92] 	DATA $4299,$003C,$0000,$0000
	SRCFILE "text.bas",92
	DECLE 17049
	DECLE 60
	DECLE 0
	DECLE 0
	;[93] 	DATA $4921,$0078,$3000,$1010
	SRCFILE "text.bas",93
	DECLE 18721
	DECLE 120
	DECLE 12288
	DECLE 4112
	;[94] 	DATA $2422,$00C7,$0000,$0000
	SRCFILE "text.bas",94
	DECLE 9250
	DECLE 199
	DECLE 0
	DECLE 0
	;[95] 	DATA $9212,$008C,$0000,$0000
	SRCFILE "text.bas",95
	DECLE 37394
	DECLE 140
	DECLE 0
	DECLE 0
	;[96] 	DATA $0102,$4040,$0C00,$0404
	SRCFILE "text.bas",96
	DECLE 258
	DECLE 16448
	DECLE 3072
	DECLE 1028
	;[97] 	DATA $1008,$00E1,$0000,$0000
	SRCFILE "text.bas",97
	DECLE 4104
	DECLE 225
	DECLE 0
	DECLE 0
	;[98] 	DATA $0808,$001C,$0000,$0000
	SRCFILE "text.bas",98
	DECLE 2056
	DECLE 28
	DECLE 0
	DECLE 0
	;[99] 	DATA $9292,$0067,$0F00,$0906
	SRCFILE "text.bas",99
	DECLE 37522
	DECLE 103
	DECLE 3840
	DECLE 2310
	;[100] 	DATA $1212,$0019,$0000,$0000
	SRCFILE "text.bas",100
	DECLE 4626
	DECLE 25
	DECLE 0
	DECLE 0
	;[101] 	DATA $4949,$009D,$0000,$4848
	SRCFILE "text.bas",101
	DECLE 18761
	DECLE 157
	DECLE 0
	DECLE 18504
	;[102] 	DATA $203C,$009C,$0800,$0808
	SRCFILE "text.bas",102
	DECLE 8252
	DECLE 156
	DECLE 2048
	DECLE 2056
	;[103] 	DATA $2225,$001D,$0000,$0000
	SRCFILE "text.bas",103
	DECLE 8741
	DECLE 29
	DECLE 0
	DECLE 0
	;[104] 	DATA $0101,$0083,$0000,$0000
	SRCFILE "text.bas",104
	DECLE 257
	DECLE 131
	DECLE 0
	DECLE 0
	;[105] 	DATA $0101,$008B,$0000,$0000
	SRCFILE "text.bas",105
	DECLE 257
	DECLE 139
	DECLE 0
	DECLE 0
	;[106] 	DATA $0A0A,$00FF,$6000,$2020
	SRCFILE "text.bas",106
	DECLE 2570
	DECLE 255
	DECLE 24576
	DECLE 8224
	;[107] 	DATA $0909,$001E,$0000,$0000
	SRCFILE "text.bas",107
	DECLE 2313
	DECLE 30
	DECLE 0
	DECLE 0
	;[108] 
	SRCFILE "text.bas",108
	;[109] 'text_bitmaps_6:
	SRCFILE "text.bas",109
	;[110] 	DATA $3C42,$0000,$0000,$0000
	SRCFILE "text.bas",110
	DECLE 15426
	DECLE 0
	DECLE 0
	DECLE 0
	;[111] 	DATA $7849,$0000,$1030,$1C10
	SRCFILE "text.bas",111
	DECLE 30793
	DECLE 0
	DECLE 4144
	DECLE 7184
	;[112] 	DATA $C724,$0000,$0000,$7000
	SRCFILE "text.bas",112
	DECLE 50980
	DECLE 0
	DECLE 0
	DECLE 28672
	;[113] 	DATA $8C92,$0000,$0000,$C600
	SRCFILE "text.bas",113
	DECLE 35986
	DECLE 0
	DECLE 0
	DECLE 50688
	;[114] 	DATA $4001,$0040,$040C,$1C04
	SRCFILE "text.bas",114
	DECLE 16385
	DECLE 64
	DECLE 1036
	DECLE 7172
	;[115] 	DATA $E110,$0000,$0000,$0600
	SRCFILE "text.bas",115
	DECLE 57616
	DECLE 0
	DECLE 0
	DECLE 1536
	;[116] 	DATA $1C08,$0000,$0000,$7C00
	SRCFILE "text.bas",116
	DECLE 7176
	DECLE 0
	DECLE 0
	DECLE 31744
	;[117] 	DATA $6792,$0000,$060F,$0909
	SRCFILE "text.bas",117
	DECLE 26514
	DECLE 0
	DECLE 1551
	DECLE 2313
	;[118] 	DATA $1912,$0000,$0000,$0C00
	SRCFILE "text.bas",118
	DECLE 6418
	DECLE 0
	DECLE 0
	DECLE 3072
	;[119] 	DATA $9D49,$0000,$4800,$FD48
	SRCFILE "text.bas",119
	DECLE 40265
	DECLE 0
	DECLE 18432
	DECLE 64840
	;[120] 	DATA $9C20,$0000,$0808,$C008
	SRCFILE "text.bas",120
	DECLE 39968
	DECLE 0
	DECLE 2056
	DECLE 49160
	;[121] 	DATA $1D22,$0000,$0000,$C700
	SRCFILE "text.bas",121
	DECLE 7458
	DECLE 0
	DECLE 0
	DECLE 50944
	;[122] 	DATA $8301,$0000,$0000,$5C00
	SRCFILE "text.bas",122
	DECLE 33537
	DECLE 0
	DECLE 0
	DECLE 23552
	;[123] 	DATA $8B01,$0000,$0000,$CD00
	SRCFILE "text.bas",123
	DECLE 35585
	DECLE 0
	DECLE 0
	DECLE 52480
	;[124] 	DATA $FF0A,$0000,$2060,$AE20
	SRCFILE "text.bas",124
	DECLE 65290
	DECLE 0
	DECLE 8288
	DECLE 44576
	;[125] 	DATA $1E09,$0000,$0000,$0000
	SRCFILE "text.bas",125
	DECLE 7689
	DECLE 0
	DECLE 0
	DECLE 0
	;[126] 
	SRCFILE "text.bas",126
	;[127] 'text_bitmaps_7:
	SRCFILE "text.bas",127
	;[128] 	DATA $003C,$0000,$0000,$0000
	SRCFILE "text.bas",128
	DECLE 60
	DECLE 0
	DECLE 0
	DECLE 0
	;[129] 	DATA $0078,$3000,$1010,$121C
	SRCFILE "text.bas",129
	DECLE 120
	DECLE 12288
	DECLE 4112
	DECLE 4636
	;[130] 	DATA $00C7,$0000,$0000,$0970
	SRCFILE "text.bas",130
	DECLE 199
	DECLE 0
	DECLE 0
	DECLE 2416
	;[131] 	DATA $008C,$0000,$0000,$09C6
	SRCFILE "text.bas",131
	DECLE 140
	DECLE 0
	DECLE 0
	DECLE 2502
	;[132] 	DATA $4040,$0C00,$0404,$241C
	SRCFILE "text.bas",132
	DECLE 16448
	DECLE 3072
	DECLE 1028
	DECLE 9244
	;[133] 	DATA $00E1,$0000,$0000,$0906
	SRCFILE "text.bas",133
	DECLE 225
	DECLE 0
	DECLE 0
	DECLE 2310
	;[134] 	DATA $001C,$0000,$0000,$247C
	SRCFILE "text.bas",134
	DECLE 28
	DECLE 0
	DECLE 0
	DECLE 9340
	;[135] 	DATA $0067,$0F00,$0906,$0F09
	SRCFILE "text.bas",135
	DECLE 103
	DECLE 3840
	DECLE 2310
	DECLE 3849
	;[136] 	DATA $0019,$0000,$0000,$120C
	SRCFILE "text.bas",136
	DECLE 25
	DECLE 0
	DECLE 0
	DECLE 4620
	;[137] 	DATA $009D,$0000,$4848,$48FD
	SRCFILE "text.bas",137
	DECLE 157
	DECLE 0
	DECLE 18504
	DECLE 18685
	;[138] 	DATA $009C,$0800,$0808,$21C0
	SRCFILE "text.bas",138
	DECLE 156
	DECLE 2048
	DECLE 2056
	DECLE 8640
	;[139] 	DATA $001D,$0000,$0000,$02C7
	SRCFILE "text.bas",139
	DECLE 29
	DECLE 0
	DECLE 0
	DECLE 711
	;[140] 	DATA $0083,$0000,$0000,$495C
	SRCFILE "text.bas",140
	DECLE 131
	DECLE 0
	DECLE 0
	DECLE 18780
	;[141] 	DATA $008B,$0000,$0000,$26CD
	SRCFILE "text.bas",141
	DECLE 139
	DECLE 0
	DECLE 0
	DECLE 9933
	;[142] 	DATA $00FF,$6000,$2020,$28AE
	SRCFILE "text.bas",142
	DECLE 255
	DECLE 24576
	DECLE 8224
	DECLE 10414
	;[143] 	DATA $001E,$0000,$0000,$0000
	SRCFILE "text.bas",143
	DECLE 30
	DECLE 0
	DECLE 0
	DECLE 0
	;[144] 
	SRCFILE "text.bas",144
	;[145] 'text_bitmaps_8:
	SRCFILE "text.bas",145
	;[146] 	DATA $0000,$0000,$0000,$0000
	SRCFILE "text.bas",146
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 0
	;[147] 	DATA $0000,$1030,$1C10,$1212
	SRCFILE "text.bas",147
	DECLE 0
	DECLE 4144
	DECLE 7184
	DECLE 4626
	;[148] 	DATA $0000,$0000,$7000,$3809
	SRCFILE "text.bas",148
	DECLE 0
	DECLE 0
	DECLE 28672
	DECLE 14345
	;[149] 	DATA $0000,$0000,$C600,$8F09
	SRCFILE "text.bas",149
	DECLE 0
	DECLE 0
	DECLE 50688
	DECLE 36617
	;[150] 	DATA $0040,$040C,$1C04,$2424
	SRCFILE "text.bas",150
	DECLE 64
	DECLE 1036
	DECLE 7172
	DECLE 9252
	;[151] 	DATA $0000,$0000,$0600,$0909
	SRCFILE "text.bas",151
	DECLE 0
	DECLE 0
	DECLE 1536
	DECLE 2313
	;[152] 	DATA $0000,$0000,$7C00,$2424
	SRCFILE "text.bas",152
	DECLE 0
	DECLE 0
	DECLE 31744
	DECLE 9252
	;[153] 	DATA $0000,$060F,$0909,$090F
	SRCFILE "text.bas",153
	DECLE 0
	DECLE 1551
	DECLE 2313
	DECLE 2319
	;[154] 	DATA $0000,$0000,$0C00,$1212
	SRCFILE "text.bas",154
	DECLE 0
	DECLE 0
	DECLE 3072
	DECLE 4626
	;[155] 	DATA $0000,$4800,$FD48,$4848
	SRCFILE "text.bas",155
	DECLE 0
	DECLE 18432
	DECLE 64840
	DECLE 18504
	;[156] 	DATA $0000,$0808,$C008,$E021
	SRCFILE "text.bas",156
	DECLE 0
	DECLE 2056
	DECLE 49160
	DECLE 57377
	;[157] 	DATA $0000,$0000,$C700,$8202
	SRCFILE "text.bas",157
	DECLE 0
	DECLE 0
	DECLE 50944
	DECLE 33282
	;[158] 	DATA $0000,$0000,$5C00,$A949
	SRCFILE "text.bas",158
	DECLE 0
	DECLE 0
	DECLE 23552
	DECLE 43337
	;[159] 	DATA $0000,$0000,$CD00,$2426
	SRCFILE "text.bas",159
	DECLE 0
	DECLE 0
	DECLE 52480
	DECLE 9254
	;[160] 	DATA $0000,$2060,$AE20,$3028
	SRCFILE "text.bas",160
	DECLE 0
	DECLE 8288
	DECLE 44576
	DECLE 12328
	;[161] 	DATA $0000,$0000,$0000,$0000
	SRCFILE "text.bas",161
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 0
	;[162] 
	SRCFILE "text.bas",162
	;[163] 'text_bitmaps_9:
	SRCFILE "text.bas",163
	;[164] 	DATA $0000,$0000,$0000,$0000
	SRCFILE "text.bas",164
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 0
	;[165] 	DATA $3000,$1010,$121C,$1212
	SRCFILE "text.bas",165
	DECLE 12288
	DECLE 4112
	DECLE 4636
	DECLE 4626
	;[166] 	DATA $0000,$0000,$0970,$4838
	SRCFILE "text.bas",166
	DECLE 0
	DECLE 0
	DECLE 2416
	DECLE 18488
	;[167] 	DATA $0000,$0000,$09C6,$488F
	SRCFILE "text.bas",167
	DECLE 0
	DECLE 0
	DECLE 2502
	DECLE 18575
	;[168] 	DATA $0C00,$0404,$241C,$2424
	SRCFILE "text.bas",168
	DECLE 3072
	DECLE 1028
	DECLE 9244
	DECLE 9252
	;[169] 	DATA $0000,$0000,$0906,$0909
	SRCFILE "text.bas",169
	DECLE 0
	DECLE 0
	DECLE 2310
	DECLE 2313
	;[170] 	DATA $0000,$0000,$247C,$2424
	SRCFILE "text.bas",170
	DECLE 0
	DECLE 0
	DECLE 9340
	DECLE 9252
	;[171] 	DATA $0F00,$0906,$0F09,$1009
	SRCFILE "text.bas",171
	DECLE 3840
	DECLE 2310
	DECLE 3849
	DECLE 4105
	;[172] 	DATA $0000,$0000,$120C,$9212
	SRCFILE "text.bas",172
	DECLE 0
	DECLE 0
	DECLE 4620
	DECLE 37394
	;[173] 	DATA $0000,$4848,$48FD,$4948
	SRCFILE "text.bas",173
	DECLE 0
	DECLE 18504
	DECLE 18685
	DECLE 18760
	;[174] 	DATA $0800,$0808,$21C0,$20E0
	SRCFILE "text.bas",174
	DECLE 2048
	DECLE 2056
	DECLE 8640
	DECLE 8416
	;[175] 	DATA $0000,$0000,$02C7,$4282
	SRCFILE "text.bas",175
	DECLE 0
	DECLE 0
	DECLE 711
	DECLE 17026
	;[176] 	DATA $0000,$0000,$495C,$A9A9
	SRCFILE "text.bas",176
	DECLE 0
	DECLE 0
	DECLE 18780
	DECLE 43433
	;[177] 	DATA $0000,$0000,$26CD,$2424
	SRCFILE "text.bas",177
	DECLE 0
	DECLE 0
	DECLE 9933
	DECLE 9252
	;[178] 	DATA $6000,$2020,$28AE,$2830
	SRCFILE "text.bas",178
	DECLE 24576
	DECLE 8224
	DECLE 10414
	DECLE 10288
	;[179] 	DATA $0000,$0000,$0000,$0000
	SRCFILE "text.bas",179
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 0
	;[180] 
	SRCFILE "text.bas",180
	;[181] 'text_bitmaps_10:
	SRCFILE "text.bas",181
	;[182] 	DATA $0000,$0000,$0000,$0000
	SRCFILE "text.bas",182
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 0
	;[183] 	DATA $1030,$1C10,$1212,$3C12
	SRCFILE "text.bas",183
	DECLE 4144
	DECLE 7184
	DECLE 4626
	DECLE 15378
	;[184] 	DATA $0000,$7000,$3809,$7D48
	SRCFILE "text.bas",184
	DECLE 0
	DECLE 28672
	DECLE 14345
	DECLE 32072
	;[185] 	DATA $0000,$C600,$8F09,$8748
	SRCFILE "text.bas",185
	DECLE 0
	DECLE 50688
	DECLE 36617
	DECLE 34632
	;[186] 	DATA $040C,$1C04,$2424,$1E24
	SRCFILE "text.bas",186
	DECLE 1036
	DECLE 7172
	DECLE 9252
	DECLE 7716
	;[187] 	DATA $0000,$0600,$0909,$0609
	SRCFILE "text.bas",187
	DECLE 0
	DECLE 1536
	DECLE 2313
	DECLE 1545
	;[188] 	DATA $0000,$7C00,$2424,$7624
	SRCFILE "text.bas",188
	DECLE 0
	DECLE 31744
	DECLE 9252
	DECLE 30244
	;[189] 	DATA $060F,$0909,$090F,$3910
	SRCFILE "text.bas",189
	DECLE 1551
	DECLE 2313
	DECLE 2319
	DECLE 14608
	;[190] 	DATA $0000,$0C00,$1212,$CC92
	SRCFILE "text.bas",190
	DECLE 0
	DECLE 3072
	DECLE 4626
	DECLE 52370
	;[191] 	DATA $4800,$FD48,$4848,$6D49
	SRCFILE "text.bas",191
	DECLE 18432
	DECLE 64840
	DECLE 18504
	DECLE 27977
	;[192] 	DATA $0808,$C008,$E021,$F120
	SRCFILE "text.bas",192
	DECLE 2056
	DECLE 49160
	DECLE 57377
	DECLE 61728
	;[193] 	DATA $0000,$C700,$8202,$8142
	SRCFILE "text.bas",193
	DECLE 0
	DECLE 50944
	DECLE 33282
	DECLE 33090
	;[194] 	DATA $0000,$5C00,$A949,$10A9
	SRCFILE "text.bas",194
	DECLE 0
	DECLE 23552
	DECLE 43337
	DECLE 4265
	;[195] 	DATA $0000,$CD00,$2426,$CE24
	SRCFILE "text.bas",195
	DECLE 0
	DECLE 52480
	DECLE 9254
	DECLE 52772
	;[196] 	DATA $2060,$AE20,$3028,$7628
	SRCFILE "text.bas",196
	DECLE 8288
	DECLE 44576
	DECLE 12328
	DECLE 30248
	;[197] 	DATA $0000,$0000,$0000,$0000
	SRCFILE "text.bas",197
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 0
	;[198]     
	SRCFILE "text.bas",198
	;ENDFILE
	;FILE MiNTY.bas
	;[800]     INCLUDE "Sounds.bas"
	SRCFILE "MiNTY.bas",800
	;FILE Sounds.bas
	;[1] WelcomeSound:
	SRCFILE "Sounds.bas",1
	; WELCOMESOUND
label_WELCOMESOUND:	;[2] 	DATA $0c2f,$003B
	SRCFILE "Sounds.bas",2
	DECLE 3119
	DECLE 59
	;[3] 	DATA $0c2f,$003B
	SRCFILE "Sounds.bas",3
	DECLE 3119
	DECLE 59
	;[4] 	DATA $061f,$003B
	SRCFILE "Sounds.bas",4
	DECLE 1567
	DECLE 59
	;[5] 	DATA $061f,$003B
	SRCFILE "Sounds.bas",5
	DECLE 1567
	DECLE 59
	;[6] 	DATA $123e,$003B
	SRCFILE "Sounds.bas",6
	DECLE 4670
	DECLE 59
	;[7] 	DATA $123e,$003B
	SRCFILE "Sounds.bas",7
	DECLE 4670
	DECLE 59
	;[8] 	DATA $0c2e,$003B
	SRCFILE "Sounds.bas",8
	DECLE 3118
	DECLE 59
	;[9] 	DATA $0c2e,$003B
	SRCFILE "Sounds.bas",9
	DECLE 3118
	DECLE 59
	;[10] 	DATA $061d,$003B
	SRCFILE "Sounds.bas",10
	DECLE 1565
	DECLE 59
	;[11] 	DATA $061d,$003B
	SRCFILE "Sounds.bas",11
	DECLE 1565
	DECLE 59
	;[12] 	DATA $123d,$003B
	SRCFILE "Sounds.bas",12
	DECLE 4669
	DECLE 59
	;[13] 	DATA $123d,$003B
	SRCFILE "Sounds.bas",13
	DECLE 4669
	DECLE 59
	;[14] 	DATA $0c2c,$003B
	SRCFILE "Sounds.bas",14
	DECLE 3116
	DECLE 59
	;[15] 	DATA $0c2c,$003B
	SRCFILE "Sounds.bas",15
	DECLE 3116
	DECLE 59
	;[16] 	DATA $061c,$003B
	SRCFILE "Sounds.bas",16
	DECLE 1564
	DECLE 59
	;[17] 	DATA $061c,$003B
	SRCFILE "Sounds.bas",17
	DECLE 1564
	DECLE 59
	;[18] 	DATA $123b,$003B
	SRCFILE "Sounds.bas",18
	DECLE 4667
	DECLE 59
	;[19] 	DATA $123b,$003B
	SRCFILE "Sounds.bas",19
	DECLE 4667
	DECLE 59
	;[20] 	DATA $0c2b,$003B
	SRCFILE "Sounds.bas",20
	DECLE 3115
	DECLE 59
	;[21] 	DATA $0c2b,$003B
	SRCFILE "Sounds.bas",21
	DECLE 3115
	DECLE 59
	;[22] 	DATA $061a,$003B
	SRCFILE "Sounds.bas",22
	DECLE 1562
	DECLE 59
	;[23] 	DATA $061a,$003B
	SRCFILE "Sounds.bas",23
	DECLE 1562
	DECLE 59
	;[24] 	DATA $123a,$003B
	SRCFILE "Sounds.bas",24
	DECLE 4666
	DECLE 59
	;[25] 	DATA $123a,$003B
	SRCFILE "Sounds.bas",25
	DECLE 4666
	DECLE 59
	;[26] 	DATA $0c29,$003B
	SRCFILE "Sounds.bas",26
	DECLE 3113
	DECLE 59
	;[27] 	DATA $0c29,$003B
	SRCFILE "Sounds.bas",27
	DECLE 3113
	DECLE 59
	;[28] 	DATA $0619,$003B
	SRCFILE "Sounds.bas",28
	DECLE 1561
	DECLE 59
	;[29] 	DATA $0619,$003B
	SRCFILE "Sounds.bas",29
	DECLE 1561
	DECLE 59
	;[30] 	DATA $1238,$003B
	SRCFILE "Sounds.bas",30
	DECLE 4664
	DECLE 59
	;[31] 	DATA $1238,$003B
	SRCFILE "Sounds.bas",31
	DECLE 4664
	DECLE 59
	;[32] 	DATA $0c28,$003B
	SRCFILE "Sounds.bas",32
	DECLE 3112
	DECLE 59
	;[33] 	DATA $0c28,$003B
	SRCFILE "Sounds.bas",33
	DECLE 3112
	DECLE 59
	;[34] 	DATA $0617,$003B
	SRCFILE "Sounds.bas",34
	DECLE 1559
	DECLE 59
	;[35] 	DATA $0617,$003B
	SRCFILE "Sounds.bas",35
	DECLE 1559
	DECLE 59
	;[36] 	DATA $1237,$003B
	SRCFILE "Sounds.bas",36
	DECLE 4663
	DECLE 59
	;[37] 	DATA $1237,$003B
	SRCFILE "Sounds.bas",37
	DECLE 4663
	DECLE 59
	;[38] 	DATA $0c26,$003B
	SRCFILE "Sounds.bas",38
	DECLE 3110
	DECLE 59
	;[39] 	DATA $0c26,$003B
	SRCFILE "Sounds.bas",39
	DECLE 3110
	DECLE 59
	;[40] 	DATA $0616,$003B
	SRCFILE "Sounds.bas",40
	DECLE 1558
	DECLE 59
	;[41] 	DATA $0616,$003B
	SRCFILE "Sounds.bas",41
	DECLE 1558
	DECLE 59
	;[42] 	DATA $1235,$003B
	SRCFILE "Sounds.bas",42
	DECLE 4661
	DECLE 59
	;[43] 	DATA $1235,$003B
	SRCFILE "Sounds.bas",43
	DECLE 4661
	DECLE 59
	;[44] 	DATA $0c25,$003B
	SRCFILE "Sounds.bas",44
	DECLE 3109
	DECLE 59
	;[45] 	DATA $0c25,$003B
	SRCFILE "Sounds.bas",45
	DECLE 3109
	DECLE 59
	;[46] 	DATA $0614,$003B
	SRCFILE "Sounds.bas",46
	DECLE 1556
	DECLE 59
	;[47] 	DATA $0614,$003B
	SRCFILE "Sounds.bas",47
	DECLE 1556
	DECLE 59
	;[48] 	DATA $1234,$003B
	SRCFILE "Sounds.bas",48
	DECLE 4660
	DECLE 59
	;[49] 	DATA $1234,$003B
	SRCFILE "Sounds.bas",49
	DECLE 4660
	DECLE 59
	;[50] 	DATA $0c23,$003B
	SRCFILE "Sounds.bas",50
	DECLE 3107
	DECLE 59
	;[51] 	DATA $0c23,$003B
	SRCFILE "Sounds.bas",51
	DECLE 3107
	DECLE 59
	;[52] 	DATA $0613,$003B
	SRCFILE "Sounds.bas",52
	DECLE 1555
	DECLE 59
	;[53] 	DATA $0613,$003B
	SRCFILE "Sounds.bas",53
	DECLE 1555
	DECLE 59
	;[54] 	DATA $1232,$003B
	SRCFILE "Sounds.bas",54
	DECLE 4658
	DECLE 59
	;[55] 	DATA $1232,$003B
	SRCFILE "Sounds.bas",55
	DECLE 4658
	DECLE 59
	;[56] 	DATA $0c22,$003B
	SRCFILE "Sounds.bas",56
	DECLE 3106
	DECLE 59
	;[57] 	DATA $0c22,$003B
	SRCFILE "Sounds.bas",57
	DECLE 3106
	DECLE 59
	;[58] 	DATA $0c22,$003B
	SRCFILE "Sounds.bas",58
	DECLE 3106
	DECLE 59
	;[59] 	DATA $0c21,$003B
	SRCFILE "Sounds.bas",59
	DECLE 3105
	DECLE 59
	;[60] 	DATA $0c21,$003B
	SRCFILE "Sounds.bas",60
	DECLE 3105
	DECLE 59
	;[61] 	DATA $0c21,$003B
	SRCFILE "Sounds.bas",61
	DECLE 3105
	DECLE 59
	;[62] 	DATA $0c21,$003B
	SRCFILE "Sounds.bas",62
	DECLE 3105
	DECLE 59
	;[63] 	DATA $0000
	SRCFILE "Sounds.bas",63
	DECLE 0
	;[64] 
	SRCFILE "Sounds.bas",64
	;[65] 
	SRCFILE "Sounds.bas",65
	;[66] InputSound:
	SRCFILE "Sounds.bas",66
	; INPUTSOUND
label_INPUTSOUND:	;[67] 	DATA $533b,$0038
	SRCFILE "Sounds.bas",67
	DECLE 21307
	DECLE 56
	;[68] 	DATA $5337,$0038
	SRCFILE "Sounds.bas",68
	DECLE 21303
	DECLE 56
	;[69] 	DATA $5334,$0038
	SRCFILE "Sounds.bas",69
	DECLE 21300
	DECLE 56
	;[70] 	DATA $5332,$0038
	SRCFILE "Sounds.bas",70
	DECLE 21298
	DECLE 56
	;[71] 	DATA $5331,$0038
	SRCFILE "Sounds.bas",71
	DECLE 21297
	DECLE 56
	;[72] 	DATA $5331,$0038
	SRCFILE "Sounds.bas",72
	DECLE 21297
	DECLE 56
	;[73] 	DATA $5331,$0038
	SRCFILE "Sounds.bas",73
	DECLE 21297
	DECLE 56
	;[74] 	DATA $0000
	SRCFILE "Sounds.bas",74
	DECLE 0
	;[75] 
	SRCFILE "Sounds.bas",75
	;[76] '	DATA $0233,$193B
	SRCFILE "Sounds.bas",76
	;[77] '	DATA $02e0,$1a3B
	SRCFILE "Sounds.bas",77
	;[78] '	DATA $01df,$1a3B
	SRCFILE "Sounds.bas",78
	;[79] '	DATA $038e,$1b3B
	SRCFILE "Sounds.bas",79
	;[80] '	DATA $013f,$1b3B
	SRCFILE "Sounds.bas",80
	;[81] '	DATA $0420,$1c3B
	SRCFILE "Sounds.bas",81
	;[82] '	DATA $0091,$1c3B
	SRCFILE "Sounds.bas",82
	;[83] '	DATA $04c2,$1d3B
	SRCFILE "Sounds.bas",83
	;[84] '	DATA $0451,$1d3B
	SRCFILE "Sounds.bas",84
	;[85] '	DATA $0500,$1e3B
	SRCFILE "Sounds.bas",85
	;[86] '	DATA $03ff,$1e3B
	SRCFILE "Sounds.bas",86
	;[87] '	DATA $05ae,$1f3B
	SRCFILE "Sounds.bas",87
	;[88] '	DATA $035f,$1f3B
	SRCFILE "Sounds.bas",88
	;[89] '	DATA $0000
	SRCFILE "Sounds.bas",89
	;ENDFILE
	;FILE MiNTY.bas
	;[801]     INCLUDE "font.bas"
	SRCFILE "MiNTY.bas",801
	;FILE font.bas
	;[1] Init_font: PROCEDURE
	SRCFILE "font.bas",1
	; INIT_FONT
label_INIT_FONT:	PROC
	BEGIN
	;[2] 	DEFINE 23,16,font_0
	SRCFILE "font.bas",2
	MVII #23,R0
	MVO R0,_gram_target
	MVII #16,R0
	MVO R0,_gram_total
	MVII #label_FONT_0,R0
	MVO R0,_gram_bitmap
	;[3] 	WAIT
	SRCFILE "font.bas",3
	CALL _wait
	;[4] 	DEFINE 39,16,font_1
	SRCFILE "font.bas",4
	MVII #39,R0
	MVO R0,_gram_target
	MVII #16,R0
	MVO R0,_gram_total
	MVII #label_FONT_1,R0
	MVO R0,_gram_bitmap
	;[5] 	WAIT
	SRCFILE "font.bas",5
	CALL _wait
	;[6] 	DEFINE 55,9,font_2
	SRCFILE "font.bas",6
	MVII #55,R0
	MVO R0,_gram_target
	MVII #9,R0
	MVO R0,_gram_total
	MVII #label_FONT_2,R0
	MVO R0,_gram_bitmap
	;[7] 	WAIT
	SRCFILE "font.bas",7
	CALL _wait
	;[8]     END
	SRCFILE "font.bas",8
	RETURN
	ENDP
	;[9] 
	SRCFILE "font.bas",9
	;[10] 
	SRCFILE "font.bas",10
	;[11] font_0:
	SRCFILE "font.bas",11
	; FONT_0
label_FONT_0:	;[12]     DATA $180C,$3030,$3030,$0C18
	SRCFILE "font.bas",12
	DECLE 6156
	DECLE 12336
	DECLE 12336
	DECLE 3096
	;[13]     DATA $1830,$0C0C,$0C0C,$3018
	SRCFILE "font.bas",13
	DECLE 6192
	DECLE 3084
	DECLE 3084
	DECLE 12312
	;[14] 	DATA $663C,$7E6E,$6676,$003C
	SRCFILE "font.bas",14
	DECLE 26172
	DECLE 32366
	DECLE 26230
	DECLE 60
	;[15] 	DATA $3818,$1878,$1818,$0018
	SRCFILE "font.bas",15
	DECLE 14360
	DECLE 6264
	DECLE 6168
	DECLE 24
	;[16] 	DATA $663C,$0C06,$3018,$007E
	SRCFILE "font.bas",16
	DECLE 26172
	DECLE 3078
	DECLE 12312
	DECLE 126
	;[17] 	DATA $663C,$1C06,$6606,$003C
	SRCFILE "font.bas",17
	DECLE 26172
	DECLE 7174
	DECLE 26118
	DECLE 60
	;[18] 	DATA $3C1C,$CC6C,$0CFE,$000C
	SRCFILE "font.bas",18
	DECLE 15388
	DECLE 52332
	DECLE 3326
	DECLE 12
	;[19] 	DATA $607E,$067C,$6606,$003C
	SRCFILE "font.bas",19
	DECLE 24702
	DECLE 1660
	DECLE 26118
	DECLE 60
	;[20] 	DATA $301C,$7C60,$6666,$003C
	SRCFILE "font.bas",20
	DECLE 12316
	DECLE 31840
	DECLE 26214
	DECLE 60
	;[21] 	DATA $067E,$0C06,$1818,$0018
	SRCFILE "font.bas",21
	DECLE 1662
	DECLE 3078
	DECLE 6168
	DECLE 24
	;[22] 	DATA $663C,$3C66,$6666,$003C
	SRCFILE "font.bas",22
	DECLE 26172
	DECLE 15462
	DECLE 26214
	DECLE 60
	;[23] 	DATA $663C,$3E66,$0C06,$0038
	SRCFILE "font.bas",23
	DECLE 26172
	DECLE 15974
	DECLE 3078
	DECLE 56
	;[24] 	DATA $663C,$7E66,$6666,$0066
	SRCFILE "font.bas",24
	DECLE 26172
	DECLE 32358
	DECLE 26214
	DECLE 102
	;[25] 	DATA $667C,$7C66,$6666,$007C
	SRCFILE "font.bas",25
	DECLE 26236
	DECLE 31846
	DECLE 26214
	DECLE 124
	;[26] 	DATA $301E,$6060,$3060,$001E
	SRCFILE "font.bas",26
	DECLE 12318
	DECLE 24672
	DECLE 12384
	DECLE 30
	;[27] 	DATA $6C78,$6666,$6C66,$0078
	SRCFILE "font.bas",27
	DECLE 27768
	DECLE 26214
	DECLE 27750
	DECLE 120
	;[28] font_1:
	SRCFILE "font.bas",28
	; FONT_1
label_FONT_1:	;[29] 	DATA $607E,$7860,$6060,$007E
	SRCFILE "font.bas",29
	DECLE 24702
	DECLE 30816
	DECLE 24672
	DECLE 126
	;[30] 	DATA $607E,$7860,$6060,$0060
	SRCFILE "font.bas",30
	DECLE 24702
	DECLE 30816
	DECLE 24672
	DECLE 96
	;[31] 	DATA $663C,$6E60,$6666,$003E
	SRCFILE "font.bas",31
	DECLE 26172
	DECLE 28256
	DECLE 26214
	DECLE 62
	;[32] 	DATA $183C,$1818,$1818,$003C
	SRCFILE "font.bas",32
	DECLE 6204
	DECLE 6168
	DECLE 6168
	DECLE 60
	;[33] 	DATA $0606,$0606,$6606,$003C
	SRCFILE "font.bas",33
	DECLE 1542
	DECLE 1542
	DECLE 26118
	DECLE 60
	;[34] 	DATA $CCC6,$F0D8,$CCD8,$00C6
	SRCFILE "font.bas",34
	DECLE 52422
	DECLE 61656
	DECLE 52440
	DECLE 198
	;[35] 	DATA $EEC6,$D6FE,$C6C6,$00C6
	SRCFILE "font.bas",35
	DECLE 61126
	DECLE 55038
	DECLE 50886
	DECLE 198
	;[36] 	DATA $E6C6,$DEF6,$C6CE,$00C6
	SRCFILE "font.bas",36
	DECLE 59078
	DECLE 57078
	DECLE 50894
	DECLE 198
	;[37] 	DATA $663C,$6666,$6666,$003C
	SRCFILE "font.bas",37
	DECLE 26172
	DECLE 26214
	DECLE 26214
	DECLE 60
	;[38] 	DATA $667C,$7C66,$6060,$0060
	SRCFILE "font.bas",38
	DECLE 26236
	DECLE 31846
	DECLE 24672
	DECLE 96
	;[39] 	DATA $CC78,$CCCC,$DCCC,$007E
	SRCFILE "font.bas",39
	DECLE 52344
	DECLE 52428
	DECLE 56524
	DECLE 126
	;[40] 	DATA $667C,$7C66,$666C,$0066
	SRCFILE "font.bas",40
	DECLE 26236
	DECLE 31846
	DECLE 26220
	DECLE 102
	;[41] 	DATA $663C,$3C70,$660E,$003C
	SRCFILE "font.bas",41
	DECLE 26172
	DECLE 15472
	DECLE 26126
	DECLE 60
	;[42] 	DATA $6666,$6666,$6666,$003C
	SRCFILE "font.bas",42
	DECLE 26214
	DECLE 26214
	DECLE 26214
	DECLE 60
	;[43] 	DATA $6666,$6666,$3C3C,$0018
	SRCFILE "font.bas",43
	DECLE 26214
	DECLE 26214
	DECLE 15420
	DECLE 24
	;[44] 	DATA $C6C6,$D6C6,$EEFE,$00C6
	SRCFILE "font.bas",44
	DECLE 50886
	DECLE 54982
	DECLE 61182
	DECLE 198
	;[45] font_2:
	SRCFILE "font.bas",45
	; FONT_2
label_FONT_2:	;[46] 	DATA $66C3,$183C,$663C,$00C3
	SRCFILE "font.bas",46
	DECLE 26307
	DECLE 6204
	DECLE 26172
	DECLE 195
	;[47] 	DATA $66C3,$183C,$1818,$0018
	SRCFILE "font.bas",47
	DECLE 26307
	DECLE 6204
	DECLE 6168
	DECLE 24
	;[48] 	DATA $0CFE,$3018,$C060,$00FE
	SRCFILE "font.bas",48
	DECLE 3326
	DECLE 12312
	DECLE 49248
	DECLE 254
	;[49] 	DATA $6C38,$7668,$CEDC,$007B
	SRCFILE "font.bas",49
	DECLE 27704
	DECLE 30312
	DECLE 52956
	DECLE 123
	;[50] 	DATA $0000,$0000,$0000,$FE00
	SRCFILE "font.bas",50
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 65024
	;[51] 	DATA $3E18,$3C60,$7C06,$0018
	SRCFILE "font.bas",51
	DECLE 15896
	DECLE 15456
	DECLE 31750
	DECLE 24
	;[52] 	DATA $180E,$7018,$1818,$000E
	SRCFILE "font.bas",52
	DECLE 6158
	DECLE 28696
	DECLE 6168
	DECLE 14
	;[53] 	DATA $1818,$1818,$1818,$0018
	SRCFILE "font.bas",53
	DECLE 6168
	DECLE 6168
	DECLE 6168
	DECLE 24
	;[54] 	DATA $1870,$0E18,$1818,$0070
	SRCFILE "font.bas",54
	DECLE 6256
	DECLE 3608
	DECLE 6168
	DECLE 112
	;[55] 
	SRCFILE "font.bas",55
	;[56] ASCII_table:
	SRCFILE "font.bas",56
	; ASCII_TABLE
label_ASCII_TABLE:	;[57]     'SP !	"	#	$	%	&	'	(	)	*	+	,	-	.	/
	SRCFILE "font.bas",57
	;[58]     DATA $0000,$0008,$0010,$0018,$09E0,$0028,$09D0,$0038,$08B8,$08C0,$0050,$0058,$0060,$0068,$0070,$0078
	SRCFILE "font.bas",58
	DECLE 0
	DECLE 8
	DECLE 16
	DECLE 24
	DECLE 2528
	DECLE 40
	DECLE 2512
	DECLE 56
	DECLE 2232
	DECLE 2240
	DECLE 80
	DECLE 88
	DECLE 96
	DECLE 104
	DECLE 112
	DECLE 120
	;[59]     '0	1	2	3	4	5	6	7	8	9	:	;	<	=	>	?
	SRCFILE "font.bas",59
	;[60] 	DATA $08C8,$08D0,$08D8,$08E0,$08E8,$08F0,$08F8,$0900,$0908,$0910,$00D0,$00D8,$00E0,$00E8,$00F0,$00F8
	SRCFILE "font.bas",60
	DECLE 2248
	DECLE 2256
	DECLE 2264
	DECLE 2272
	DECLE 2280
	DECLE 2288
	DECLE 2296
	DECLE 2304
	DECLE 2312
	DECLE 2320
	DECLE 208
	DECLE 216
	DECLE 224
	DECLE 232
	DECLE 240
	DECLE 248
	;[61]     '@	A	B	C	D	E	F	G	H	I	J	K	L	M	N	O
	SRCFILE "font.bas",61
	;[62]     DATA $0100,$0918,$0920,$0928,$0930,$0938,$0940,$0948,$0140,$0950,$0958,$0960,$0160,$0968,$0970,$0978
	SRCFILE "font.bas",62
	DECLE 256
	DECLE 2328
	DECLE 2336
	DECLE 2344
	DECLE 2352
	DECLE 2360
	DECLE 2368
	DECLE 2376
	DECLE 320
	DECLE 2384
	DECLE 2392
	DECLE 2400
	DECLE 352
	DECLE 2408
	DECLE 2416
	DECLE 2424
	;[63]     'P	Q	R	S	T	U	V	W	X	Y	Z	[	\	]	^	_
	SRCFILE "font.bas",63
	;[64] 	DATA $0980,$0988,$0990,$0998,$01A0,$09A0,$09A8,$09B0,$09B8,$09C0,$09C8,$01D8,$01E0,$01E8,$01F0,$09D8
	SRCFILE "font.bas",64
	DECLE 2432
	DECLE 2440
	DECLE 2448
	DECLE 2456
	DECLE 416
	DECLE 2464
	DECLE 2472
	DECLE 2480
	DECLE 2488
	DECLE 2496
	DECLE 2504
	DECLE 472
	DECLE 480
	DECLE 488
	DECLE 496
	DECLE 2520
	;[65]     '`	a	b	c	d	e	f	g	h	i	j	k	l	m	n	o
	SRCFILE "font.bas",65
	;[66] '    DATA $0200,$0918,$0920,$0928,$0930,$0938,$0940,$0948,$0140,$0950,$0958,$0960,$0160,$0968,$0970,$0978
	SRCFILE "font.bas",66
	;[67]     DATA $0200,$0208,$0210,$0218,$0220,$0228,$0230,$0238,$0240,$0248,$0250,$0258,$0260,$0268,$0270,$0278
	SRCFILE "font.bas",67
	DECLE 512
	DECLE 520
	DECLE 528
	DECLE 536
	DECLE 544
	DECLE 552
	DECLE 560
	DECLE 568
	DECLE 576
	DECLE 584
	DECLE 592
	DECLE 600
	DECLE 608
	DECLE 616
	DECLE 624
	DECLE 632
	;[68]     'p	q	r	s	t	u	v	w	x	y	z	{	|	}	~	DEL
	SRCFILE "font.bas",68
	;[69] '	DATA $0980,$0988,$0990,$0998,$01A0,$09A0,$09A8,$09B0,$09B8,$09C0,$09C8,$09E8,$09F0,$09F8,$02F0,$0000
	SRCFILE "font.bas",69
	;[70] 	DATA $0280,$0288,$0290,$0298,$02A0,$02A8,$02B0,$02B8,$02C0,$02C8,$02D0,$09E8,$09F0,$09F8,$02F0,$0000
	SRCFILE "font.bas",70
	DECLE 640
	DECLE 648
	DECLE 656
	DECLE 664
	DECLE 672
	DECLE 680
	DECLE 688
	DECLE 696
	DECLE 704
	DECLE 712
	DECLE 720
	DECLE 2536
	DECLE 2544
	DECLE 2552
	DECLE 752
	DECLE 0
	;[71] 
	SRCFILE "font.bas",71
	;ENDFILE
	;FILE MiNTY.bas
	;[802] 
	SRCFILE "MiNTY.bas",802
	;[803] Icons:
	SRCFILE "MiNTY.bas",803
	; ICONS
label_ICONS:	;[804]     DATA $E000,$E2FE,$8282,$00FE
	SRCFILE "MiNTY.bas",804
	DECLE 57344
	DECLE 58110
	DECLE 33410
	DECLE 254
	;[805]     DATA $3800,$D644,$54CE,$0038
	SRCFILE "MiNTY.bas",805
	DECLE 14336
	DECLE 54852
	DECLE 21710
	DECLE 56
	;[806] 
	SRCFILE "MiNTY.bas",806
	;[807] Slider:
	SRCFILE "MiNTY.bas",807
	; SLIDER
label_SLIDER:	;[808]     DATA $7C7C,$7C7C,$7C7C,$7C7C
	SRCFILE "MiNTY.bas",808
	DECLE 31868
	DECLE 31868
	DECLE 31868
	DECLE 31868
	;[809]     DATA $7C7C,$7C7C,$7C7C,$7C7C
	SRCFILE "MiNTY.bas",809
	DECLE 31868
	DECLE 31868
	DECLE 31868
	DECLE 31868
	;[810]     DATA $8282,$8282,$8282,$8282
	SRCFILE "MiNTY.bas",810
	DECLE 33410
	DECLE 33410
	DECLE 33410
	DECLE 33410
	;[811]     DATA $8282,$8282,$8282,$FE82
	SRCFILE "MiNTY.bas",811
	DECLE 33410
	DECLE 33410
	DECLE 33410
	DECLE 65154
	;[812] 
	SRCFILE "MiNTY.bas",812
	;[813] In_Progress:
	SRCFILE "MiNTY.bas",813
	; IN_PROGRESS
label_IN_PROGRESS:	;[814]     DATA $002C,$0000,$0000,$0000
	SRCFILE "MiNTY.bas",814
	DECLE 44
	DECLE 0
	DECLE 0
	DECLE 0
	;[815]     DATA $0214,$0000,$0000,$0000
	SRCFILE "MiNTY.bas",815
	DECLE 532
	DECLE 0
	DECLE 0
	DECLE 0
	;[816]     DATA $0208,$0001,$0000,$0000
	SRCFILE "MiNTY.bas",816
	DECLE 520
	DECLE 1
	DECLE 0
	DECLE 0
	;[817]     DATA $0004,$0101,$0000,$0000
	SRCFILE "MiNTY.bas",817
	DECLE 4
	DECLE 257
	DECLE 0
	DECLE 0
	;[818]     DATA $0200,$0100,$0001,$0000
	SRCFILE "MiNTY.bas",818
	DECLE 512
	DECLE 256
	DECLE 1
	DECLE 0
	;[819]     DATA $0000,$0001,$0101,$0000
	SRCFILE "MiNTY.bas",819
	DECLE 0
	DECLE 1
	DECLE 257
	DECLE 0
	;[820]     DATA $0000,$0100,$0100,$0002
	SRCFILE "MiNTY.bas",820
	DECLE 0
	DECLE 256
	DECLE 256
	DECLE 2
	;[821]     DATA $0000,$0000,$0001,$0402
	SRCFILE "MiNTY.bas",821
	DECLE 0
	DECLE 0
	DECLE 1
	DECLE 1026
	;[822]     DATA $0000,$0000,$0100,$0C00
	SRCFILE "MiNTY.bas",822
	DECLE 0
	DECLE 0
	DECLE 256
	DECLE 3072
	;[823]     DATA $0000,$0000,$0000,$1802
	SRCFILE "MiNTY.bas",823
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 6146
	;[824]     DATA $0000,$0000,$0000,$3400
	SRCFILE "MiNTY.bas",824
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 13312
	;[825]     DATA $0000,$0000,$0000,$2840
	SRCFILE "MiNTY.bas",825
	DECLE 0
	DECLE 0
	DECLE 0
	DECLE 10304
	;[826]     DATA $0000,$0000,$8000,$1040
	SRCFILE "MiNTY.bas",826
	DECLE 0
	DECLE 0
	DECLE 32768
	DECLE 4160
	;[827]     DATA $0000,$0000,$8080,$2000
	SRCFILE "MiNTY.bas",827
	DECLE 0
	DECLE 0
	DECLE 32896
	DECLE 8192
	;[828]     DATA $0000,$8000,$0080,$0040
	SRCFILE "MiNTY.bas",828
	DECLE 0
	DECLE 32768
	DECLE 128
	DECLE 64
	;[829]     DATA $0000,$8080,$8000,$0000
	SRCFILE "MiNTY.bas",829
	DECLE 0
	DECLE 32896
	DECLE 32768
	DECLE 0
	;[830]     DATA $4000,$0080,$0080,$0000
	SRCFILE "MiNTY.bas",830
	DECLE 16384
	DECLE 128
	DECLE 128
	DECLE 0
	;[831]     DATA $4020,$8000,$0000,$0000
	SRCFILE "MiNTY.bas",831
	DECLE 16416
	DECLE 32768
	DECLE 0
	DECLE 0
	;[832]     DATA $0030,$0080,$0000,$0000
	SRCFILE "MiNTY.bas",832
	DECLE 48
	DECLE 128
	DECLE 0
	DECLE 0
	;[833]     DATA $4018,$0000,$0000,$0000
	SRCFILE "MiNTY.bas",833
	DECLE 16408
	DECLE 0
	DECLE 0
	DECLE 0
	;[834] 
	SRCFILE "MiNTY.bas",834
	;[835] Title_text:
	SRCFILE "MiNTY.bas",835
	; TITLE_TEXT
label_TITLE_TEXT:	;[836] 	DATA $183C,$2400,$3C3C,$FF3C
	SRCFILE "MiNTY.bas",836
	DECLE 6204
	DECLE 9216
	DECLE 15420
	DECLE 65340
	;[837] 	DATA $9193,$90F0,$9392,$FF93
	SRCFILE "MiNTY.bas",837
	DECLE 37267
	DECLE 37104
	DECLE 37778
	DECLE 65427
	;[838] 	DATA $9090,$1C9C,$1C1C,$FF9C
	SRCFILE "MiNTY.bas",838
	DECLE 37008
	DECLE 7324
	DECLE 7196
	DECLE 65436
	;[839] 	DATA $2327,$F8F0,$FCFC,$FFFC
	SRCFILE "MiNTY.bas",839
	DECLE 8999
	DECLE 63728
	DECLE 64764
	DECLE 65532
	;[840] 	DATA $1E9E,$7E3E,$FEFE,$FFFE
	SRCFILE "MiNTY.bas",840
	DECLE 7838
	DECLE 32318
	DECLE 65278
	DECLE 65534
	;[841] 	DATA $0909,$3C79,$7E3C,$FF7E
	SRCFILE "MiNTY.bas",841
	DECLE 2313
	DECLE 15481
	DECLE 32316
	DECLE 65406
	;[842] 	DATA $F3F3,$A7F3,$0FA7,$FF4F
	SRCFILE "MiNTY.bas",842
	DECLE 62451
	DECLE 42995
	DECLE 4007
	DECLE 65359
	;[843] 
	SRCFILE "MiNTY.bas",843
	;[844] Title_Wave:
	SRCFILE "MiNTY.bas",844
	; TITLE_WAVE
label_TITLE_WAVE:	;[845]     DATA $F3C0,$FFFF,$FFFF,$FFFF
	SRCFILE "MiNTY.bas",845
	DECLE 62400
	DECLE 65535
	DECLE 65535
	DECLE 65535
	;[846]     DATA $FC30,$FFFF,$FFFF,$FFFF
	SRCFILE "MiNTY.bas",846
	DECLE 64560
	DECLE 65535
	DECLE 65535
	DECLE 65535
	;[847]     DATA $3F0C,$FFFF,$FFFF,$FFFF
	SRCFILE "MiNTY.bas",847
	DECLE 16140
	DECLE 65535
	DECLE 65535
	DECLE 65535
	;[848]     DATA $CF03,$FFFF,$FFFF,$FFFF
	SRCFILE "MiNTY.bas",848
	DECLE 52995
	DECLE 65535
	DECLE 65535
	DECLE 65535
	;[849] 
	SRCFILE "MiNTY.bas",849
	;[850] Title_cards:
	SRCFILE "MiNTY.bas",850
	; TITLE_CARDS
label_TITLE_CARDS:	;[851] 	DATA $0838,$0840,$0848,$0850,$0858,$0860,$0868,$22F8
	SRCFILE "MiNTY.bas",851
	DECLE 2104
	DECLE 2112
	DECLE 2120
	DECLE 2128
	DECLE 2136
	DECLE 2144
	DECLE 2152
	DECLE 8952
	;[852] 
	SRCFILE "MiNTY.bas",852
	;[853] Help_text:
	SRCFILE "MiNTY.bas",853
	; HELP_TEXT
label_HELP_TEXT:	;[854] 	DATA $1808,$080A,$000A,$0000
	SRCFILE "MiNTY.bas",854
	DECLE 6152
	DECLE 2058
	DECLE 10
	DECLE 0
	;[855] 	DATA $A8AE,$A8EC,$00AE,$0000
	SRCFILE "MiNTY.bas",855
	DECLE 43182
	DECLE 43244
	DECLE 174
	DECLE 0
	;[856] 	DATA $8A8E,$888E,$00E8,$0000
	SRCFILE "MiNTY.bas",856
	DECLE 35470
	DECLE 34958
	DECLE 232
	DECLE 0
	;[857] 
	SRCFILE "MiNTY.bas",857
	;[858] Help_cards:
	SRCFILE "MiNTY.bas",858
	; HELP_CARDS
label_HELP_CARDS:	;[859] 	DATA $1872,$187A,$1882
	SRCFILE "MiNTY.bas",859
	DECLE 6258
	DECLE 6266
	DECLE 6274
	;[860] 
	SRCFILE "MiNTY.bas",860
	;[861] ContCode:
	SRCFILE "MiNTY.bas",861
	; CONTCODE
label_CONTCODE:	;[862]     DATA 129,65,33,130,66,34,132,68,36,136,72,40,160,96,192,4,20,22,6,2,18,19,3,1,17,25,9,8,24,28,12
	SRCFILE "MiNTY.bas",862
	DECLE 129
	DECLE 65
	DECLE 33
	DECLE 130
	DECLE 66
	DECLE 34
	DECLE 132
	DECLE 68
	DECLE 36
	DECLE 136
	DECLE 72
	DECLE 40
	DECLE 160
	DECLE 96
	DECLE 192
	DECLE 4
	DECLE 20
	DECLE 22
	DECLE 6
	DECLE 2
	DECLE 18
	DECLE 19
	DECLE 3
	DECLE 1
	DECLE 17
	DECLE 25
	DECLE 9
	DECLE 8
	DECLE 24
	DECLE 28
	DECLE 12
	;[863] 
	SRCFILE "MiNTY.bas",863
	;[864] MainAction:
	SRCFILE "MiNTY.bas",864
	; MAINACTION
label_MAINACTION:	;[865]     DATA ACTION_DISPHELP        ' 1
	SRCFILE "MiNTY.bas",865
	DECLE 7
	;[866]     DATA ACTION_DISPINFO        ' 2
	SRCFILE "MiNTY.bas",866
	DECLE 8
	;[867]     DATA ACTION_DISPSETTINGS    ' 3
	SRCFILE "MiNTY.bas",867
	DECLE 9
	;[868]     DATA ACTION_NONE            ' 4
	SRCFILE "MiNTY.bas",868
	DECLE 0
	;[869]     DATA ACTION_NONE            ' 5
	SRCFILE "MiNTY.bas",869
	DECLE 0
	;[870]     DATA ACTION_NONE            ' 6
	SRCFILE "MiNTY.bas",870
	DECLE 0
	;[871]     DATA ACTION_PAGEDOWN        ' 7
	SRCFILE "MiNTY.bas",871
	DECLE 5
	;[872]     DATA ACTION_UP              ' 8
	SRCFILE "MiNTY.bas",872
	DECLE 2
	;[873]     DATA ACTION_PAGEUP          ' 9
	SRCFILE "MiNTY.bas",873
	DECLE 4
	;[874]     DATA ACTION_EXIT            ' CLR
	SRCFILE "MiNTY.bas",874
	DECLE 6
	;[875]     DATA ACTION_DOWN            ' 0
	SRCFILE "MiNTY.bas",875
	DECLE 3
	;[876]     DATA ACTION_SELECT          ' ENT
	SRCFILE "MiNTY.bas",876
	DECLE 1
	;[877]     DATA ACTION_PAGEUP          ' BUT_UP
	SRCFILE "MiNTY.bas",877
	DECLE 4
	;[878]     DATA ACTION_PAGEDOWN        ' BUT_LEFT
	SRCFILE "MiNTY.bas",878
	DECLE 5
	;[879]     DATA ACTION_PAGEDOWN        ' BUT_RIGHT
	SRCFILE "MiNTY.bas",879
	DECLE 5
	;[880]     DATA ACTION_UP              ' N
	SRCFILE "MiNTY.bas",880
	DECLE 2
	;[881]     DATA ACTION_UP              ' NNE
	SRCFILE "MiNTY.bas",881
	DECLE 2
	;[882]     DATA ACTION_NONE            ' NE
	SRCFILE "MiNTY.bas",882
	DECLE 0
	;[883]     DATA ACTION_NONE            ' NEE
	SRCFILE "MiNTY.bas",883
	DECLE 0
	;[884]     DATA ACTION_PAGEDOWN        ' E
	SRCFILE "MiNTY.bas",884
	DECLE 5
	;[885]     DATA ACTION_NONE            ' SEE
	SRCFILE "MiNTY.bas",885
	DECLE 0
	;[886]     DATA ACTION_NONE            ' SE
	SRCFILE "MiNTY.bas",886
	DECLE 0
	;[887]     DATA ACTION_DOWN            ' SSE
	SRCFILE "MiNTY.bas",887
	DECLE 3
	;[888]     DATA ACTION_DOWN            ' S
	SRCFILE "MiNTY.bas",888
	DECLE 3
	;[889]     DATA ACTION_DOWN            ' SSW
	SRCFILE "MiNTY.bas",889
	DECLE 3
	;[890]     DATA ACTION_NONE            ' SW
	SRCFILE "MiNTY.bas",890
	DECLE 0
	;[891]     DATA ACTION_NONE            ' SWW
	SRCFILE "MiNTY.bas",891
	DECLE 0
	;[892]     DATA ACTION_PAGEUP          ' W
	SRCFILE "MiNTY.bas",892
	DECLE 4
	;[893]     DATA ACTION_NONE            ' NWW
	SRCFILE "MiNTY.bas",893
	DECLE 0
	;[894]     DATA ACTION_NONE            ' NW
	SRCFILE "MiNTY.bas",894
	DECLE 0
	;[895]     DATA ACTION_UP              ' NNW
	SRCFILE "MiNTY.bas",895
	DECLE 2
	;ENDFILE
	;ENDFILE
	SRCFILE "",0
	;
	; Epilogue for IntyBASIC programs
	; by Oscar Toledo G.  http://nanochess.org/
	;
	; Revision: Jan/30/2014. Moved GRAM code below MOB updates.
	;                        Added comments.
	; Revision: Feb/26/2014. Optimized access to collision registers
	;                        per DZ-Jay suggestion. Added scrolling
	;                        routines with optimization per intvnut
	;                        suggestion. Added border/mask support.
	; Revision: Apr/02/2014. Added support to set MODE (color stack
	;                        or foreground/background), added support
	;                        for SCREEN statement.
	; Revision: Aug/19/2014. Solved bug in bottom scroll, moved an
	;                        extra unneeded line.
	; Revision: Aug/26/2014. Integrated music player and NTSC/PAL
	;                        detection.
	; Revision: Oct/24/2014. Adjust in some comments.
	; Revision: Nov/13/2014. Integrated Joseph Zbiciak's routines
	;                        for printing numbers.
	; Revision: Nov/17/2014. Redesigned MODE support to use a single
	;                        variable.
	; Revision: Nov/21/2014. Added Intellivoice support routines made
	;                        by Joseph Zbiciak.
	; Revision: Dec/11/2014. Optimized keypad decode routines.
	; Revision: Jan/25/2015. Added marker for insertion of ON FRAME GOSUB
	; Revision: Feb/17/2015. Allows to deactivate music player (PLAY NONE)
	; Revision: Apr/21/2015. Accelerates common case of keypad not pressed.
	;                        Added ECS ROM disable code.
	; Revision: Apr/22/2015. Added Joseph Zbiciak accelerated multiplication
	;                        routines.
	; Revision: Jun/04/2015. Optimized play_music (per GroovyBee suggestion)
	; Revision: Jul/25/2015. Added infinite loop at start to avoid crashing
	;                        with empty programs. Solved bug where _color
	;                        didn't started with white.
	; Revision: Aug/20/2015. Moved ECS mapper disable code so nothing gets
	;                        after it (GroovyBee 42K sample code)
	; Revision: Aug/21/2015. Added Joseph Zbiciak routines for JLP Flash
	;                        handling.
	; Revision: Aug/31/2015. Added CPYBLK2 for SCREEN fifth argument.
	; Revision: Sep/01/2015. Defined labels Q1 and Q2 as alias.
	; Revision: Jan/22/2016. Music player allows not to use noise channel
	;                        for drums. Allows setting music volume.
	; Revision: Jan/23/2016. Added jump inside of music (for MUSIC JUMP)
	; Revision: May/03/2016. Preserves current mode in bit 0 of _mode_select
	; Revision: Oct/21/2016. Added C7 in notes table, it was missing. (thanks
	;                        mmarrero)
	; Revision: Jan/09/2018. Initializes scroll offset registers (useful when
	;                        starting from $4800). Uses slightly less space.
	; Revision: Feb/05/2018. Added IV_HUSH.
	; Revision: Mar/01/2018. Added support for music tracker over ECS.
	; Revision: Sep/25/2018. Solved bug in mixer for ECS drums.
	; Revision: Oct/30/2018. Small optimization in music player.
	; Revision: Jan/09/2019. Solved bug where it would play always like
	;                        PLAY SIMPLE NO DRUMS.
	; Revision: May/18/2019. Solved bug where drums failed in ECS side.
	; Revision: Jul/24/2025. Solves potential BUSRQ miss when using PLAY.
	;

	;
	; Avoids empty programs to crash
	; 
stuck:	B stuck

	ROM.SelectDefaultSegment

	;
	; Copy screen helper for SCREEN wide statement
	;

CPYBLK2:	PROC
	MOVR R0,R3		; Offset
	MOVR R5,R2
	PULR R0
	PULR R1
	PULR R5
	PULR R4
	PSHR R2
	SUBR R1,R3

@@1:	PSHR R3
	MOVR R1,R3		; Init line copy
@@2:	MVI@ R4,R2		; Copy line
	MVO@ R2,R5
	DECR R3
	BNE @@2
	PULR R3		 ; Add offset to start in next line
	ADDR R3,R4
	SUBR R1,R5
	ADDI #20,R5
	DECR R0		 ; Count lines
	BNE @@1

	RETURN
	ENDP

	;
	; Copy screen helper for SCREEN statement
	;
CPYBLK:	PROC
	BEGIN
	MOVR R3,R4
	MOVR R2,R5

@@1:	MOVR R1,R3	      ; Init line copy
@@2:	MVI@ R4,R2	      ; Copy line
	MVO@ R2,R5
	DECR R3
	BNE @@2
	MVII #20,R3	     ; Add offset to start in next line
	SUBR R1,R3
	ADDR R3,R4
	ADDR R3,R5
	DECR R0		 ; Count lines
	BNE @@1
	RETURN
	ENDP

	;
	; Wait for interruption
	;
_wait:  PROC

    IF intybasic_keypad
	MVI $01FF,R0
	COMR R0
	ANDI #$FF,R0
	CMP _cnt1_p0,R0
	BNE @@2
	CMP _cnt1_p1,R0
	BNE @@2
	TSTR R0		; Accelerates common case of key not pressed
	MVII #_keypad_table+13,R4
	BEQ @@4
	MVII #_keypad_table,R4
    REPEAT 6
	CMP@ R4,R0
	BEQ @@4
	CMP@ R4,R0
	BEQ @@4
    ENDR
	INCR R4
@@4:    SUBI #_keypad_table+1,R4
	MVO R4,_cnt1_key

@@2:    MVI _cnt1_p1,R1
	MVO R1,_cnt1_p0
	MVO R0,_cnt1_p1

	MVI $01FE,R0
	COMR R0
	ANDI #$FF,R0
	CMP _cnt2_p0,R0
	BNE @@5
	CMP _cnt2_p1,R0
	BNE @@5
	TSTR R0		; Accelerates common case of key not pressed
	MVII #_keypad_table+13,R4
	BEQ @@7
	MVII #_keypad_table,R4
    REPEAT 6
	CMP@ R4,R0
	BEQ @@7
	CMP@ R4,R0
	BEQ @@7
    ENDR

	INCR R4
@@7:    SUBI #_keypad_table+1,R4
	MVO R4,_cnt2_key

@@5:    MVI _cnt2_p1,R1
	MVO R1,_cnt2_p0
	MVO R0,_cnt2_p1
    ENDI

	CLRR    R0
	MVO     R0,_int	 ; Clears waiting flag
@@1:	CMP     _int,  R0       ; Waits for change
	BEQ     @@1
	JR      R5	      ; Returns
	ENDP

	;
	; Keypad table
	;
_keypad_table:	  PROC
	DECLE $48,$81,$41,$21,$82,$42,$22,$84,$44,$24,$88,$28
	ENDP

_set_isr:	PROC
	MVI@ R5,R0
	MVO R0,ISRVEC
	SWAP R0
	MVO R0,ISRVEC+1
	JR R5
	ENDP

	;
	; Interruption routine
	;
_int_vector:     PROC

    IF intybasic_stack
	CMPI #$308,R6
	BNC @@vs
	MVO R0,$20	; Enables display
	MVI $21,R0	; Activates Color Stack mode
	CLRR R0
	MVO R0,$28
	MVO R0,$29
	MVO R0,$2A
	MVO R0,$2B
	MVII #@@vs1,R4
	MVII #$200,R5
	MVII #20,R1
@@vs2:	MVI@ R4,R0
	MVO@ R0,R5
	DECR R1
	BNE @@vs2
	RETURN

	; Stack Overflow message
@@vs1:	DECLE 0,0,0,$33*8+7,$54*8+7,$41*8+7,$43*8+7,$4B*8+7,$00*8+7
	DECLE $4F*8+7,$56*8+7,$45*8+7,$52*8+7,$46*8+7,$4C*8+7
	DECLE $4F*8+7,$57*8+7,0,0,0

@@vs:
    ENDI

	MVII #1,R1
	MVO R1,_int	; Indicates interrupt happened.

	MVI _mode_select,R0
	SARC R0,2
	BNE @@ds
	MVO R0,$20	; Enables display
@@ds:	BNC @@vi14
	MVO R0,$21	; Foreground/background mode
	BNOV @@vi0
	B @@vi15

@@vi14:	MVI $21,R0	; Color stack mode
	BNOV @@vi0
	CLRR R1
	MVI _color,R0
	MVO R0,$28
	SWAP R0
	MVO R0,$29
	SLR R0,2
	SLR R0,2
	MVO R0,$2A
	SWAP R0
	MVO R0,$2B
@@vi15:
	MVO R1,_mode_select
	MVII #7,R0
	MVO R0,_color	   ; Default color for PRINT "string"
@@vi0:

	BEGIN

	MVI _border_color,R0
	MVO     R0,     $2C     ; Border color
	MVI _border_mask,R0
	MVO     R0,     $32     ; Border mask
    IF intybasic_col
	;
	; Save collision registers for further use and clear them
	;
	MVII #$18,R4
	MVII #_col0,R5
	MVI@ R4,R0
	MVO@ R0,R5  ; _col0
	MVI@ R4,R0
	MVO@ R0,R5  ; _col1
	MVI@ R4,R0
	MVO@ R0,R5  ; _col2
	MVI@ R4,R0
	MVO@ R0,R5  ; _col3
	MVI@ R4,R0
	MVO@ R0,R5  ; _col4
	MVI@ R4,R0
	MVO@ R0,R5  ; _col5
	MVI@ R4,R0
	MVO@ R0,R5  ; _col6
	MVI@ R4,R0
	MVO@ R0,R5  ; _col7
    ENDI
	
    IF intybasic_scroll

	;
	; Scrolling things
	;
	MVI _scroll_x,R0
	MVO R0,$30
	MVI _scroll_y,R0
	MVO R0,$31
    ENDI

	;
	; Updates sprites (MOBs)
	;
	MVII #_mobs,R4
	CLRR R5		; X-coordinates
    REPEAT 8
	MVI@ R4,R0
	MVO@ R0,R5
	MVI@ R4,R0
	MVO@ R0,R5
	MVI@ R4,R0
	MVO@ R0,R5
    ENDR
    IF intybasic_col
	CLRR R0		; Erase collision bits (R5 = $18)
	MVO@ R0,R5
	MVO@ R0,R5
	MVO@ R0,R5
	MVO@ R0,R5
	MVO@ R0,R5
	MVO@ R0,R5
	MVO@ R0,R5
	MVO@ R0,R5
    ENDI

    IF intybasic_music
     	MVI _ntsc,R0
	RRC R0,1	 ; PAL?
	BNC @@vo97      ; Yes, always emit sound
	MVI _music_frame,R0
	INCR R0
	CMPI #6,R0
	BNE @@vo14
	CLRR R0
@@vo14:	MVO R0,_music_frame
	BEQ @@vo15
@@vo97:	CALL _emit_sound
    IF intybasic_music_ecs
	CALL _emit_sound_ecs
    ENDI
@@vo15:
    ENDI

	;
	; Detect GRAM definition
	;
	MVI _gram_bitmap,R4
	TSTR R4
	BEQ @@vi1
	MVI _gram_target,R1
	SLL R1,2
	SLL R1,1
	ADDI #$3800,R1
	MOVR R1,R5
	MVI _gram_total,R0
@@vi3:
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	DECR R0
	BNE @@vi3
	MVO R0,_gram_bitmap
@@vi1:
	MVI _gram2_bitmap,R4
	TSTR R4
	BEQ @@vii1
	MVI _gram2_target,R1
	SLL R1,2
	SLL R1,1
	ADDI #$3800,R1
	MOVR R1,R5
	MVI _gram2_total,R0
@@vii3:
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	MVI@    R4,     R1
	MVO@    R1,     R5
	SWAP    R1
	MVO@    R1,     R5
	DECR R0
	BNE @@vii3
	MVO R0,_gram2_bitmap
@@vii1:

    IF intybasic_scroll
	;
	; Frame scroll support
	;
	MVI _scroll_d,R0
	TSTR R0
	BEQ @@vi4
	CLRR R1
	MVO R1,_scroll_d
	DECR R0     ; Left
	BEQ @@vi5
	DECR R0     ; Right
	BEQ @@vi6
	DECR R0     ; Top
	BEQ @@vi7
	DECR R0     ; Bottom
	BEQ @@vi8
	B @@vi4

@@vi5:  MVII #$0200,R4
	MOVR R4,R5
	INCR R5
	MVII #12,R1
@@vi12: MVI@ R4,R2
	MVI@ R4,R3
	REPEAT 8
	MVO@ R2,R5
	MVI@ R4,R2
	MVO@ R3,R5
	MVI@ R4,R3
	ENDR
	MVO@ R2,R5
	MVI@ R4,R2
	MVO@ R3,R5
	MVO@ R2,R5
	INCR R4
	INCR R5
	DECR R1
	BNE @@vi12
	B @@vi4

@@vi6:  MVII #$0201,R4
	MVII #$0200,R5
	MVII #12,R1
@@vi11:
	REPEAT 19
	MVI@ R4,R0
	MVO@ R0,R5
	ENDR
	INCR R4
	INCR R5
	DECR R1
	BNE @@vi11
	B @@vi4
    
	;
	; Complex routine to be ahead of STIC display
	; Moves first the top 6 lines, saves intermediate line
	; Then moves the bottom 6 lines and restores intermediate line
	;
@@vi7:  MVII #$0264,R4
	MVII #5,R1
	MVII #_scroll_buffer,R5
	REPEAT 20
	MVI@ R4,R0
	MVO@ R0,R5
	ENDR
	SUBI #40,R4
	MOVR R4,R5
	ADDI #20,R5
@@vi10:
	REPEAT 20
	MVI@ R4,R0
	MVO@ R0,R5
	ENDR
	SUBI #40,R4
	SUBI #40,R5
	DECR R1
	BNE @@vi10
	MVII #$02C8,R4
	MVII #$02DC,R5
	MVII #5,R1
@@vi13:
	REPEAT 20
	MVI@ R4,R0
	MVO@ R0,R5
	ENDR
	SUBI #40,R4
	SUBI #40,R5
	DECR R1
	BNE @@vi13
	MVII #_scroll_buffer,R4
	REPEAT 20
	MVI@ R4,R0
	MVO@ R0,R5
	ENDR
	B @@vi4

@@vi8:  MVII #$0214,R4
	MVII #$0200,R5
	MVII #$DC/4,R1
@@vi9:  
	REPEAT 4
	MVI@ R4,R0
	MVO@ R0,R5
	ENDR
	DECR R1
	BNE @@vi9
	B @@vi4

@@vi4:
    ENDI

    IF intybasic_voice
	;
	; Intellivoice support
	;
	CALL IV_ISR
    ENDI

	;
	; Random number generator
	;
	CALL _next_random

    IF intybasic_music
	; Generate sound for next frame
       	MVI _ntsc,R0
	RRC R0,1	 ; PAL?
	BNC @@vo98      ; Yes, always generate sound
	MVI _music_frame,R0
	TSTR R0
	BEQ @@vo16
@@vo98: CALL _generate_music
@@vo16:
    ENDI

	; Increase frame number
	MVI _frame,R0
	INCR R0
	MVO R0,_frame

	; This mark is for ON FRAME GOSUB support
	CALL label_PLAYSNDFN

	RETURN
	ENDP

	;
	; Generates the next random number
	;
_next_random:	PROC

MACRO _ROR
	RRC R0,1
	MOVR R0,R2
	SLR R2,2
	SLR R2,2
	ANDI #$0800,R2
	SLR R2,2
	SLR R2,2
	ANDI #$007F,R0
	XORR R2,R0
ENDM
	MVI _rand,R0
	SETC
	_ROR
	XOR _frame,R0
	_ROR
	XOR _rand,R0
	_ROR
	XORI #9,R0
	MVO R0,_rand
	JR R5
	ENDP

    IF intybasic_music

	;
	; Music player, comes from my game Princess Quest for Intellivision
	; so it's a practical tracker used in a real game ;) and with enough
	; features.
	;

	; NTSC frequency for notes (based on 3.579545 mhz)
ntsc_note_table:    PROC
	; Silence - 0
	DECLE 0
	; Octave 2 - 1
	DECLE 1721,1621,1532,1434,1364,1286,1216,1141,1076,1017,956,909
	; Octave 3 - 13
	DECLE 854,805,761,717,678,639,605,571,538,508,480,453
	; Octave 4 - 25
	DECLE 427,404,380,360,339,321,302,285,270,254,240,226
	; Octave 5 - 37
	DECLE 214,202,191,180,170,160,151,143,135,127,120,113
	; Octave 6 - 49
	DECLE 107,101,95,90,85,80,76,71,67,64,60,57
	; Octave 7 - 61
	DECLE 54
	; Space for two notes more
	ENDP

	; PAL frequency for notes (based on 4 mhz)
pal_note_table:    PROC
	; Silence - 0
	DECLE 0
	; Octava 2 - 1
	DECLE 1923,1812,1712,1603,1524,1437,1359,1276,1202,1136,1068,1016
	; Octava 3 - 13
	DECLE 954,899,850,801,758,714,676,638,601,568,536,506
	; Octava 4 - 25
	DECLE 477,451,425,402,379,358,338,319,301,284,268,253
	; Octava 5 - 37
	DECLE 239,226,213,201,190,179,169,159,150,142,134,127
	; Octava 6 - 49
	DECLE 120,113,106,100,95,89,84,80,75,71,67,63
	; Octava 7 - 61
	DECLE 60
	; Space for two notes more
	ENDP
    ENDI

	;
	; Music tracker init
	;
_init_music:	PROC
    IF intybasic_music
	MVI _ntsc,R0
	RRC R0,1
	MVII #ntsc_note_table,R0
	BC @@0
	MVII #pal_note_table,R0
@@0:	MVO R0,_music_table
	MVII #$38,R0	; $B8 blocks controllers o.O!
	MVO R0,_music_mix
    IF intybasic_music_ecs
	MVO R0,_music2_mix
    ENDI
	CLRR R0
    ELSE
	JR R5		; Tracker disabled (no PLAY statement used)
    ENDI
	ENDP

    IF intybasic_music
	;
	; Start music
	; R0 = Pointer to music
	;
_play_music:	PROC
	MVII #1,R1
	MOVR R1,R3
	MOVR R0,R2
	BEQ @@1
	MVI@ R2,R3
	INCR R2
@@1:	DIS
	MVO R2,_music_p
	MVO R2,_music_start
	SWAP R2
	MVO R2,_music_start+1
	NOP		; Avoids potential BUSRQ miss because
			; long sequence of non-interruptible MVO+SWAP.
	MVO R3,_music_t
	MVO R1,_music_tc
	EIS
	JR R5

	ENDP

	;
	; Generate music
	;
_generate_music:	PROC
	BEGIN
	MVI _music_mix,R0
	ANDI #$C0,R0
	XORI #$38,R0
	MVO R0,_music_mix
    IF intybasic_music_ecs
	MVI _music2_mix,R0
	ANDI #$C0,R0
	XORI #$38,R0
	MVO R0,_music2_mix
    ENDI
	CLRR R1			; Turn off volume for the three sound channels
	MVO R1,_music_vol1
	MVO R1,_music_vol2
	MVI _music_tc,R3
	MVO R1,_music_vol3
    IF intybasic_music_ecs
	MVO R1,_music2_vol1
	NOP
	MVO R1,_music2_vol2
	MVO R1,_music2_vol3
    ENDI
	DECR R3
	MVO R3,_music_tc
	BNE @@6
	; R3 is zero from here up to @@6
	MVI _music_p,R4
@@15:	TSTR R4		; Silence?
	BEQ @@43	; Keep quiet
@@41:	MVI@ R4,R0
	MVI@ R4,R1
	MVI _music_t,R2
	CMPI #$FA00,R1	; Volume?
	BNC @@42
    IF intybasic_music_volume
	BEQ @@40
    ENDI
	CMPI #$FF00,R1	; Speed?
	BEQ @@39
	CMPI #$FB00,R1	; Return?
	BEQ @@38
	CMPI #$FC00,R1	; Gosub?
	BEQ @@37
	CMPI #$FE00,R1	; The end?
	BEQ @@36       ; Keep quiet
;	CMPI #$FD00,R1	; Repeat?
;	BNE @@42
	MVI _music_start+1,R0
	SWAP R0
	ADD _music_start,R0
	MOVR R0,R4
	B @@15

    IF intybasic_music_volume
@@40:	
	MVO R0,_music_vol
	B @@41
    ENDI

@@39:	MVO R0,_music_t
	MOVR R0,R2
	B @@41

@@38:	MVI _music_gosub,R4
	B @@15

@@37:	MVO R4,_music_gosub
@@36:	MOVR R0,R4	; Jump, zero will make it quiet
	B @@15

@@43:	MVII #1,R0
	MVO R0,_music_tc
	B @@0
	
@@42: 	MVO R2,_music_tc    ; Restart note time
     	MVO R4,_music_p
     	
	MOVR R0,R2
	ANDI #$FF,R2
	CMPI #$3F,R2	; Sustain note?
	BEQ @@1
	MOVR R2,R4
	ANDI #$3F,R4
	MVO R4,_music_n1	; Note
	MVO R3,_music_s1	; Waveform
	ANDI #$C0,R2
	MVO R2,_music_i1	; Instrument
	
@@1:	SWAP R0
	ANDI #$FF,R0
	CMPI #$3F,R0	; Sustain note?
	BEQ @@2
	MOVR R0,R4
	ANDI #$3F,R4
	MVO R4,_music_n2	; Note
	MVO R3,_music_s2	; Waveform
	ANDI #$C0,R0
	MVO R0,_music_i2	; Instrument
	
@@2:	MOVR R1,R2
	ANDI #$FF,R2
	CMPI #$3F,R2	; Sustain note?
	BEQ @@3
	MOVR R2,R4
	ANDI #$3F,R4
	MVO R4,_music_n3	; Note
	MVO R3,_music_s3	; Waveform
	ANDI #$C0,R2
	MVO R2,_music_i3	; Instrument
	
@@3:	SWAP R1
	MVO R1,_music_n4
	MVO R3,_music_s4
	
    IF intybasic_music_ecs
	MVI _music_p,R4
	MVI@ R4,R0
	MVI@ R4,R1
	MVO R4,_music_p

	MOVR R0,R2
	ANDI #$FF,R2
	CMPI #$3F,R2	; Sustain note?
	BEQ @@33
	MOVR R2,R4
	ANDI #$3F,R4
	MVO R4,_music_n5	; Note
	MVO R3,_music_s5	; Waveform
	ANDI #$C0,R2
	MVO R2,_music_i5	; Instrument
	
@@33:	SWAP R0
	ANDI #$FF,R0
	CMPI #$3F,R0	; Sustain note?
	BEQ @@34
	MOVR R0,R4
	ANDI #$3F,R4
	MVO R4,_music_n6	; Note
	MVO R3,_music_s6	; Waveform
	ANDI #$C0,R0
	MVO R0,_music_i6	; Instrument
	
@@34:	MOVR R1,R2
	ANDI #$FF,R2
	CMPI #$3F,R2	; Sustain note?
	BEQ @@35
	MOVR R2,R4
	ANDI #$3F,R4
	MVO R4,_music_n7	; Note
	MVO R3,_music_s7	; Waveform
	ANDI #$C0,R2
	MVO R2,_music_i7	; Instrument
	
@@35:	MOVR R1,R2
	SWAP R2
	MVO R2,_music_n8
	MVO R3,_music_s8
	
    ENDI

	;
	; Construct main voice
	;
@@6:	MVI _music_n1,R3	; Read note
	TSTR R3		; There is note?
	BEQ @@7		; No, jump
	MVI _music_s1,R1
	MVI _music_i1,R2
	MOVR R1,R0
	CALL _note2freq
	MVO R3,_music_freq10	; Note in voice A
	SWAP R3
	MVO R3,_music_freq11
	MVO R1,_music_vol1
	; Increase time for instrument waveform
	INCR R0
	CMPI #$18,R0
	BNE @@20
	SUBI #$08,R0
@@20:	MVO R0,_music_s1

@@7:	MVI _music_n2,R3	; Read note
	TSTR R3		; There is note?
	BEQ @@8		; No, jump
	MVI _music_s2,R1
	MVI _music_i2,R2
	MOVR R1,R0
	CALL _note2freq
	MVO R3,_music_freq20	; Note in voice B
	SWAP R3
	MVO R3,_music_freq21
	MVO R1,_music_vol2
	; Increase time for instrument waveform
	INCR R0
	CMPI #$18,R0
	BNE @@21
	SUBI #$08,R0
@@21:	MVO R0,_music_s2

@@8:	MVI _music_n3,R3	; Read note
	TSTR R3		; There is note?
	BEQ @@9		; No, jump
	MVI _music_s3,R1
	MVI _music_i3,R2
	MOVR R1,R0
	CALL _note2freq
	MVO R3,_music_freq30	; Note in voice C
	SWAP R3
	MVO R3,_music_freq31
	MVO R1,_music_vol3
	; Increase time for instrument waveform
	INCR R0
	CMPI #$18,R0
	BNE @@22
	SUBI #$08,R0
@@22:	MVO R0,_music_s3

@@9:	MVI _music_n4,R0	; Read drum
	DECR R0		; There is drum?
	BMI @@4		; No, jump
	MVI _music_s4,R1
	       		; 1 - Strong
	BNE @@5
	CMPI #3,R1
	BGE @@12
@@10:	MVII #5,R0
	MVO R0,_music_noise
	CALL _activate_drum
	B @@12

@@5:	DECR R0		;2 - Short
	BNE @@11
	TSTR R1
	BNE @@12
	MVII #8,R0
	MVO R0,_music_noise
	CALL _activate_drum
	B @@12

@@11:	;DECR R0	; 3 - Rolling
	;BNE @@12
	CMPI #2,R1
	BLT @@10
	MVI _music_t,R0
	SLR R0,1
	CMPR R0,R1
	BLT @@12
	ADDI #2,R0
	CMPR R0,R1
	BLT @@10
	; Increase time for drum waveform
@@12:   INCR R1
	MVO R1,_music_s4

@@4:
    IF intybasic_music_ecs
	;
	; Construct main voice
	;
	MVI _music_n5,R3	; Read note
	TSTR R3		; There is note?
	BEQ @@23	; No, jump
	MVI _music_s5,R1
	MVI _music_i5,R2
	MOVR R1,R0
	CALL _note2freq
	MVO R3,_music2_freq10	; Note in voice A
	SWAP R3
	MVO R3,_music2_freq11
	MVO R1,_music2_vol1
	; Increase time for instrument waveform
	INCR R0
	CMPI #$18,R0
	BNE @@24
	SUBI #$08,R0
@@24:	MVO R0,_music_s5

@@23:	MVI _music_n6,R3	; Read note
	TSTR R3		; There is note?
	BEQ @@25		; No, jump
	MVI _music_s6,R1
	MVI _music_i6,R2
	MOVR R1,R0
	CALL _note2freq
	MVO R3,_music2_freq20	; Note in voice B
	SWAP R3
	MVO R3,_music2_freq21
	MVO R1,_music2_vol2
	; Increase time for instrument waveform
	INCR R0
	CMPI #$18,R0
	BNE @@26
	SUBI #$08,R0
@@26:	MVO R0,_music_s6

@@25:	MVI _music_n7,R3	; Read note
	TSTR R3		; There is note?
	BEQ @@27		; No, jump
	MVI _music_s7,R1
	MVI _music_i7,R2
	MOVR R1,R0
	CALL _note2freq
	MVO R3,_music2_freq30	; Note in voice C
	SWAP R3
	MVO R3,_music2_freq31
	MVO R1,_music2_vol3
	; Increase time for instrument waveform
	INCR R0
	CMPI #$18,R0
	BNE @@28
	SUBI #$08,R0
@@28:	MVO R0,_music_s7

@@27:	MVI _music_n8,R0	; Read drum
	DECR R0		; There is drum?
	BMI @@0		; No, jump
	MVI _music_s8,R1
	       		; 1 - Strong
	BNE @@29
	CMPI #3,R1
	BGE @@31
@@32:	MVII #5,R0
	MVO R0,_music2_noise
	CALL _activate_drum_ecs
	B @@31

@@29:	DECR R0		;2 - Short
	BNE @@30
	TSTR R1
	BNE @@31
	MVII #8,R0
	MVO R0,_music2_noise
	CALL _activate_drum_ecs
	B @@31

@@30:	;DECR R0	; 3 - Rolling
	;BNE @@31
	CMPI #2,R1
	BLT @@32
	MVI _music_t,R0
	SLR R0,1
	CMPR R0,R1
	BLT @@31
	ADDI #2,R0
	CMPR R0,R1
	BLT @@32
	; Increase time for drum waveform
@@31:	INCR R1
	MVO R1,_music_s8

    ENDI
@@0:	RETURN
	ENDP

	;
	; Translates note number to frequency
	; R3 = Note
	; R1 = Position in waveform for instrument
	; R2 = Instrument
	;
_note2freq:	PROC
	ADD _music_table,R3
	MVI@ R3,R3
	SWAP R2
	BEQ _piano_instrument
	RLC R2,1
	BNC _clarinet_instrument
	BPL _flute_instrument
;	BMI _bass_instrument
	ENDP

	;
	; Generates a bass
	;
_bass_instrument:	PROC
	SLL R3,2	; Lower 2 octaves
	ADDI #_bass_volume,R1
	MVI@ R1,R1	; Bass effect
    IF intybasic_music_volume
	B _global_volume
    ELSE
	JR R5
    ENDI
	ENDP

_bass_volume:	PROC
	DECLE 12,13,14,14,13,12,12,12
	DECLE 11,11,12,12,11,11,12,12
	DECLE 11,11,12,12,11,11,12,12
	ENDP

	;
	; Generates a piano
	; R3 = Frequency
	; R1 = Waveform position
	;
	; Output:
	; R3 = Frequency.
	; R1 = Volume.
	;
_piano_instrument:	PROC
	ADDI #_piano_volume,R1
	MVI@ R1,R1
    IF intybasic_music_volume
	B _global_volume
    ELSE
	JR R5
    ENDI
	ENDP

_piano_volume:	PROC
	DECLE 14,13,13,12,12,11,11,10
	DECLE 10,9,9,8,8,7,7,6
	DECLE 6,6,7,7,6,6,5,5
	ENDP

	;
	; Generate a clarinet
	; R3 = Frequency
	; R1 = Waveform position
	;
	; Output:
	; R3 = Frequency
	; R1 = Volume
	;
_clarinet_instrument:	PROC
	ADDI #_clarinet_vibrato,R1
	ADD@ R1,R3
	CLRC
	RRC R3,1	; Duplicates frequency
	ADCR R3
	ADDI #_clarinet_volume-_clarinet_vibrato,R1
	MVI@ R1,R1
    IF intybasic_music_volume
	B _global_volume
    ELSE
	JR R5
    ENDI
	ENDP

_clarinet_vibrato:	PROC
	DECLE 0,0,0,0
	DECLE -2,-4,-2,0
	DECLE 2,4,2,0
	DECLE -2,-4,-2,0
	DECLE 2,4,2,0
	DECLE -2,-4,-2,0
	ENDP

_clarinet_volume:	PROC
	DECLE 13,14,14,13,13,12,12,12
	DECLE 11,11,11,11,12,12,12,12
	DECLE 11,11,11,11,12,12,12,12
	ENDP

	;
	; Generates a flute
	; R3 = Frequency
	; R1 = Waveform position
	;
	; Output:
	; R3 = Frequency
	; R1 = Volume
	;
_flute_instrument:	PROC
	ADDI #_flute_vibrato,R1
	ADD@ R1,R3
	ADDI #_flute_volume-_flute_vibrato,R1
	MVI@ R1,R1
    IF intybasic_music_volume
	B _global_volume
    ELSE
	JR R5
    ENDI
	ENDP

_flute_vibrato:	PROC
	DECLE 0,0,0,0
	DECLE 0,1,2,1
	DECLE 0,1,2,1
	DECLE 0,1,2,1
	DECLE 0,1,2,1
	DECLE 0,1,2,1
	ENDP
		 
_flute_volume:	PROC
	DECLE 10,12,13,13,12,12,12,12
	DECLE 11,11,11,11,10,10,10,10
	DECLE 11,11,11,11,10,10,10,10
	ENDP

    IF intybasic_music_volume

_global_volume:	PROC
	MVI _music_vol,R2
	ANDI #$0F,R2
	SLL R2,2
	SLL R2,2
	ADDR R1,R2
	ADDI #@@table,R2
	MVI@ R2,R1
	JR R5

@@table:
	DECLE 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
	DECLE 0,0,0,0,0,0,0,1,1,1,1,1,1,1,1,1
	DECLE 0,0,0,0,1,1,1,1,1,1,1,2,2,2,2,2
	DECLE 0,0,0,1,1,1,1,1,2,2,2,2,2,3,3,3
	DECLE 0,0,1,1,1,1,2,2,2,2,3,3,3,4,4,4
	DECLE 0,0,1,1,1,2,2,2,3,3,3,4,4,4,5,5
	DECLE 0,0,1,1,2,2,2,3,3,4,4,4,5,5,6,6
	DECLE 0,1,1,1,2,2,3,3,4,4,5,5,6,6,7,7
	DECLE 0,1,1,2,2,3,3,4,4,5,5,6,6,7,8,8
	DECLE 0,1,1,2,2,3,4,4,5,5,6,7,7,8,8,9
	DECLE 0,1,1,2,3,3,4,5,5,6,7,7,8,9,9,10
	DECLE 0,1,2,2,3,4,4,5,6,7,7,8,9,10,10,11
	DECLE 0,1,2,2,3,4,5,6,6,7,8,9,10,10,11,12
	DECLE 0,1,2,3,4,4,5,6,7,8,9,10,10,11,12,13
	DECLE 0,1,2,3,4,5,6,7,8,8,9,10,11,12,13,14
	DECLE 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15

	ENDP

    ENDI

    IF intybasic_music_ecs
	;
	; Emits sound for ECS
	;
_emit_sound_ecs:	PROC
	MOVR R5,R1
	MVI _music_mode,R2
	SARC R2,1
	BEQ @@6
	MVII #_music2_freq10,R4
	MVII #$00F0,R5
	B _emit_sound.0

@@6:	JR R1

	ENDP

    ENDI

	;
	; Emits sound
	;
_emit_sound:	PROC
	MOVR R5,R1
	MVI _music_mode,R2
	SARC R2,1
	BEQ @@6
	MVII #_music_freq10,R4
	MVII #$01F0,R5
@@0:
	MVI@ R4,R0
	MVO@ R0,R5	; $01F0 - Channel A Period (Low 8 bits of 12)
	MVI@ R4,R0
	MVO@ R0,R5	; $01F1 - Channel B Period (Low 8 bits of 12)
	DECR R2
	BEQ @@1
	MVI@ R4,R0	
	MVO@ R0,R5	; $01F2 - Channel C Period (Low 8 bits of 12)
	INCR R5		; Avoid $01F3 - Enveloped Period (Low 8 bits of 16)
	MVI@ R4,R0
	MVO@ R0,R5	; $01F4 - Channel A Period (High 4 bits of 12)
	MVI@ R4,R0
	MVO@ R0,R5	; $01F5 - Channel B Period (High 4 bits of 12)
	MVI@ R4,R0
	MVO@ R0,R5	; $01F6 - Channel C Period (High 4 bits of 12)
	INCR R5		; Avoid $01F7 - Envelope Period (High 8 bits of 16)
	BC @@2		; Jump if playing with drums
	ADDI #2,R4
	ADDI #3,R5
	B @@3

@@2:	MVI@ R4,R0
	MVO@ R0,R5	; $01F8 - Enable Noise/Tone (bits 3-5 Noise : 0-2 Tone)
	MVI@ R4,R0	
	MVO@ R0,R5	; $01F9 - Noise Period (5 bits)
	INCR R5		; Avoid $01FA - Envelope Type (4 bits)
@@3:	MVI@ R4,R0
	MVO@ R0,R5	; $01FB - Channel A Volume
	MVI@ R4,R0
	MVO@ R0,R5	; $01FC - Channel B Volume
	MVI@ R4,R0
	MVO@ R0,R5	; $01FD - Channel C Volume
	JR R1

@@1:	INCR R4		
	INCR R5		; Avoid $01F2 and $01F3
	INCR R5		; Cannot use ADDI
	MVI@ R4,R0
	MVO@ R0,R5	; $01F4 - Channel A Period (High 4 bits of 12)
	MVI@ R4,R0
	MVO@ R0,R5	; $01F5 - Channel B Period (High 4 bits of 12)
	INCR R4
	INCR R5		; Avoid $01F6 and $01F7
	INCR R5		; Cannot use ADDI
	BC @@4		; Jump if playing with drums
	ADDI #2,R4
	ADDI #3,R5
	B @@5

@@4:	MVI@ R4,R0
	MVO@ R0,R5	; $01F8 - Enable Noise/Tone (bits 3-5 Noise : 0-2 Tone)
	MVI@ R4,R0
	MVO@ R0,R5	; $01F9 - Noise Period (5 bits)
	INCR R5		; Avoid $01FA - Envelope Type (4 bits)
@@5:	MVI@ R4,R0
	MVO@ R0,R5	; $01FB - Channel A Volume
	MVI@ R4,R0
	MVO@ R0,R5	; $01FC - Channel B Volume
@@6:	JR R1
	ENDP

	;
	; Activates drum
	;
_activate_drum:	PROC
    IF intybasic_music_volume
	BEGIN
    ENDI
	MVI _music_mode,R2
	SARC R2,1	; PLAY NO DRUMS?
	BNC @@0		; Yes, jump
	MVI _music_vol1,R0
	TSTR R0
	BNE @@1
	MVII #11,R1
    IF intybasic_music_volume
	CALL _global_volume
    ENDI
	MVO R1,_music_vol1
	MVI _music_mix,R0
	ANDI #$F6,R0
	XORI #$01,R0
	MVO R0,_music_mix
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

@@1:    MVI _music_vol2,R0
	TSTR R0
	BNE @@2
	MVII #11,R1
    IF intybasic_music_volume
	CALL _global_volume
    ENDI
	MVO R1,_music_vol2
	MVI _music_mix,R0
	ANDI #$ED,R0
	XORI #$02,R0
	MVO R0,_music_mix
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

@@2:    DECR R2		; PLAY SIMPLE?
	BEQ @@3		; Yes, jump
	MVI _music_vol3,R0
	TSTR R0
	BNE @@3
	MVII #11,R1
    IF intybasic_music_volume
	CALL _global_volume
    ENDI
	MVO R1,_music_vol3
	MVI _music_mix,R0
	ANDI #$DB,R0
	XORI #$04,R0
	MVO R0,_music_mix
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

@@3:    MVI _music_mix,R0
	ANDI #$EF,R0
	MVO R0,_music_mix
@@0:	
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

	ENDP

    IF intybasic_music_ecs
	;
	; Activates drum
	;
_activate_drum_ecs:	PROC
    IF intybasic_music_volume
	BEGIN
    ENDI
	MVI _music_mode,R2
	SARC R2,1	; PLAY NO DRUMS?
	BNC @@0		; Yes, jump
	MVI _music2_vol1,R0
	TSTR R0
	BNE @@1
	MVII #11,R1
    IF intybasic_music_volume
	CALL _global_volume
    ENDI
	MVO R1,_music2_vol1
	MVI _music2_mix,R0
	ANDI #$F6,R0
	XORI #$01,R0
	MVO R0,_music2_mix
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

@@1:    MVI _music2_vol2,R0
	TSTR R0
	BNE @@2
	MVII #11,R1
    IF intybasic_music_volume
	CALL _global_volume
    ENDI
	MVO R1,_music2_vol2
	MVI _music2_mix,R0
	ANDI #$ED,R0
	XORI #$02,R0
	MVO R0,_music2_mix
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

@@2:    DECR R2		; PLAY SIMPLE?
	BEQ @@3		; Yes, jump
	MVI _music2_vol3,R0
	TSTR R0
	BNE @@3
	MVII #11,R1
    IF intybasic_music_volume
	CALL _global_volume
    ENDI
	MVO R1,_music2_vol3
	MVI _music2_mix,R0
	ANDI #$DB,R0
	XORI #$04,R0
	MVO R0,_music2_mix
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

@@3:    MVI _music2_mix,R0
	ANDI #$EF,R0
	MVO R0,_music2_mix
@@0:	
    IF intybasic_music_volume
	RETURN
    ELSE
	JR R5
    ENDI

	ENDP

    ENDI

    ENDI
    
    IF intybasic_numbers

;;==========================================================================;;
;; IntyBASIC SDK Library: print-num.asm                                     ;;
;;--------------------------------------------------------------------------;;
;;  This library is based on a BCD display algorithm originally proposed by ;;
;;  Mark Ball (GroovyBee), with additional optimizations suggested by Joe   ;;
;;  Zbiciak (intvnut) in the AtariAge Intellivision Programming forum.  It  ;;
;;  is a novel implementation of Joe's PRNUM16() routine, intended to       ;;
;;  execute much faster.                                                    ;;
;;                                                                          ;;
;;  The algorithm was then further optimized and adapted for the            ;;
;;  P-Machinery framework by unrolling the loops, etc.  It was then         ;;
;;  modified once again to support the original PRNUM16() functionality and ;;
;;  invocation interface, and serve as a drop-in replacement in the         ;;
;;  IntyBASIC run-time framework.                                           ;;
;;--------------------------------------------------------------------------;;
;;      The file is placed into the public domain by its author.            ;;
;;      All copyrights are hereby relinquished on the routines and data in  ;;
;;      this file.  -- James Pujals (DZ-Jay), 2024                          ;;
;;==========================================================================;;

;; ======================================================================== ;;
;;  PRINT_NUM16_PAD                                                         ;;
;;  Procedure to print an unsigned 16-bit value as a decimal number, left-  ;;
;;  or right-justified, with optional pre-padding.  It also supports        ;;
;;  variable field widths.                                                  ;;
;;                                                                          ;;
;;  DESCRIPTION:                                                            ;;
;;      Depending on the entry point invoked, the number is printed in      ;;
;;      either left- or right-justified format.  Right-justified numbers    ;;
;;      are padded with leading zeros or blanks to fit the given width.     ;;
;;      Left-justified numbers are not padded, and the field width argument ;;
;;      is ignored.                                                         ;;
;;                                                                          ;;
;;      Examples:                                                           ;;
;;          Routine               Value      Field       Output             ;;
;;          ------------------  ---------  ----------  ----------           ;;
;;          PRINT_NUM16_PAD.l      123        N/A       "123"               ;;
;;          PRINT_NUM16_PAD.b      123         3        "123"               ;;
;;          PRINT_NUM16_PAD.b      123         4        " 123"              ;;
;;          PRINT_NUM16_PAD.b      123         7        "    123"           ;;
;;          PRINT_NUM16_PAD.z      123         3        "123"               ;;
;;          PRINT_NUM16_PAD.z      123         4        "0123"              ;;
;;          PRINT_NUM16_PAD.z      123         7        "0000123"           ;;
;;                                                                          ;;
;;      After doing some housekeeping preparations for the variant invoked, ;;
;;      the routine then identifies the lowest power-of-10 that is higher   ;;
;;      than the input number.  It then proceeds to divide the number by    ;;
;;      decreasing powers-of-ten to derive each digit to print, in          ;;
;;      succession.  All divisions are made by repeated subtraction.        ;;
;;                                                                          ;;
;;      The routine does not access any RAM (other than the stack), or      ;;
;;      depend on any external resources, so it is fully re-entrant.        ;;
;;                                                                          ;;
;;  CODESIZE:                                                               ;;
;;      132 words, including jump tables and unrolled loops.                ;;
;;                                                                          ;;
;; ------------------------------------------------------------------------ ;;
;;                                                                          ;;
;;  There are three entry points to this procedure:                         ;;
;;      PRINT_NUM16_PAD.l       Prints a left-justified 16-bit number.      ;;
;;                                                                          ;;
;;      PRINT_NUM16_PAD.z       Prints a right-justified 16-bit number,     ;;
;;                              padded with zeros.                          ;;
;;                                                                          ;;
;;      PRINT_NUM16_PAD.b       Prints a right-justified 16-bit number,     ;;
;;                              padded with blanks.                         ;;
;;                                                                          ;;
;;  NOTE:   The field width must be equal to, or wider than, the decimal    ;;
;;          number width, or else the output will be corrupted.  Also, the  ;;
;;          format word must be a valid BACKTAB color value.  If the format ;;
;;          includes any other bits, it may corrupt the output.             ;;
;;                                                                          ;;
;;          The routine also supports field widths larger than 5 positions, ;;
;;          padding them with zeros or blanks, as necessary.  However, no   ;;
;;          bounds-checking is performed, so it is possible to attemp to    ;;
;;          print beyond the BACKTAB bounds.                                ;;
;;                                                                          ;;
;;  INPUT for PRINT_NUM16_PAD (all variations)                              ;;
;;      R0      16-bit numeric value.                                       ;;
;;      R2      Print field width.                                          ;;
;;      R3      BACKTAB format word for prefix char.                        ;;
;;      R4      Pointer to BACKTAB destination.                             ;;
;;      R5      Pointer to invocation record, followed by return address.   ;;
;;                                                                          ;;
;;  OUTPUT                                                                  ;;
;;      R0      Trashed.                                                    ;;
;;      R1      Trashed.                                                    ;;
;;      R2      Trashed.                                                    ;;
;;      R3      Trashed (color).                                            ;;
;;      R4      Trashed  (1 word beyond end of number string in BACKTAB).   ;;
;; ======================================================================== ;;
PRNUM16		PROC
.max_width      QSET    5
.chr_clrmask    QSET    $FE07
.chr_offset     QSET    (1 SHL 3)
.digit_base     QSET    ('0' - ' ')
.lzero          QSET    (((.digit_base -  0) SHL 3) AND $FFFF)
.lzero_even     QSET    (((.digit_base -  1) SHL 3) AND $FFFF)
.lzero_odd      QSET    (((.digit_base + 10) SHL 3) AND $FFFF)

                ; --------------------------------------
                ; Left-Justified (No Padding)
                ; --------------------------------------
@@l:            BEGIN

                MVII    #.chr_offset,           R5      ; Initialize character advancement term

                ; --------------------------------------
                ; Find highest power of 10 to determine
                ; entry point to digits printing loop.
                ;   (The loop is unrolled for speed.)
                ;
                ;   pow = 4;
                ;   do {
                ;       if (val >= (10 ** pow--)) {
                ;           break;
                ;       }
                ;   } while (pow >= 0);
                ; --------------------------------------
@@__l_10_4:     CMPI    #10000, R0                      ;   if (val >= (10 ** pow--))
                BC      @@__pow4                        ;       break;

@@__l_10_3:     CMPI    #1000,  R0                      ;   if (val >= (10 ** pow--))
                BC      @@__fix_10_3                    ;       break;

@@__l_10_2:     CMPI    #100,   R0                      ;   if (val >= (10 ** pow--))
                BC      @@__pow2                        ;       break;

@@__l_10_1:     CMPI    #10,    R0                      ;   if (val >= (10 ** pow--))
                BC      @@__fix_10_1                    ;       break;

@@__l_10_0:     TSTR    R0                              ;   if (val != 0)
                BNZE    @@__pow0                        ;       break;
                B       @@__zero

                ; --------------------------------------
                ; Right-Justified: Zero-Padded
                ; --------------------------------------
@@z:            XORI    #.lzero,R3                      ; Initialize prefix to character "0" (zero).

                ; --------------------------------------
                ; Right-Justified: Blank-Padded
                ; --------------------------------------
@@b:            MOVR    R2,     R1                      ; \
                SUBI    #5,     R1                      ;  > Is field size greater than max width?
                BLE     @@__padding                     ; /     No:  Just pad field based on magnitude.
                                                        ;       Yes: Pad field until we reach max width.
                ; --------------------------------------
                ; Force padding until we reach max width
                ;   while (overflow > 0) {
                ;       print_at(prefix, pos++);
                ;       overflow--;
                ;   }
                ; --------------------------------------
                SUBR    R1,     R2                      ; R1 = overflow; R2 = max width
@@__pad_ovr:    MVO@    R3,     R4                      ; Print padding character ...
                DECR    R1                              ; \_ Is overflow done?
                BNZE    @@__pad_ovr                     ; /     No:  Continue padding.

@@__padding:    BEGIN

                MOVR    R3,     R1
                ANDI    #.chr_clrmask,          R3      ; Clear out prefix character
                MVII    #.chr_offset,           R5      ; Initialize character advancement term

                ADDI    #(@@__switch - 1),      R2      ; \_ Jump to entry point based on field width
                MVI@    R2,     PC                      ; /

@@__switch:     DECLE   @@__p_10_0  ; Width = 1: 10^0
                DECLE   @@__p_10_1  ; Width = 2: 10^1
                DECLE   @@__p_10_2  ; Width = 3: 10^2
                DECLE   @@__p_10_3  ; Width = 4: 10^3
                DECLE   @@__p_10_4  ; Width = 5: 10^4

                ; --------------------------------------
                ; Pad the field with prefix character
                ;   (The loop is unrolled for speed.)
                ;
                ;   pow = 4;  // 10^0..10^4
                ;   do {
                ;       if (val >= (10 ** pow--)) {
                ;           break;
                ;       }
                ;       print_at(prefix, pos++);
                ;   } while (pow >= 0);
                ; --------------------------------------
@@__p_10_4:     CMPI    #10000, R0                      ;   if (val >= (10 ** pow--))
                BC      @@__pow4                        ;       break;
                MVO@    R1,     R4                      ;   print_at(prefix, pos++);

@@__p_10_3:     CMPI    #1000,  R0                      ;   if (val >= (10 ** pow--))
                BC      @@__fix_10_3                    ;       break;
                MVO@    R1,     R4                      ;   print_at(prefix, pos++);

@@__p_10_2:     CMPI    #100,   R0                      ;   if (val >= (10 ** pow--))
                BC      @@__pow2                        ;       break;
                MVO@    R1,     R4                      ;   print_at(prefix, pos++);

@@__p_10_1:     CMPI    #10,    R0                      ;   if (val >= (10 ** pow--))
                BC      @@__fix_10_1                    ;       break;
                MVO@    R1,     R4                      ;   print_at(prefix, pos++);

@@__p_10_0:     TSTR    R0                              ;   if (val != 0)
                BNZE    @@__pow0                        ;       break;

                ; --------------------------------------
                ; Special case for when value is zero
                ; --------------------------------------
@@__zero:       XORI    #.lzero,R3                      ; Prepare formatted zero
                MVO@    R3,     R4                      ;       print_at(zero, pos++);
                RETURN

                ; --------------------------------------
                ; Adjust value of odd powers, for direct
                ; entry into the PRINT_NUM16() routine.
                ; --------------------------------------
@@__fix_10_1:   SUBI    #100,   R0                      ; \_ Adjust value to jump into 10^1 block
                B       @@__pow1                        ; /

@@__fix_10_3:   SUBI    #10000, R0                      ; \_ Adjust value to jump into 10^3 block
                B       @@__pow3                        ; /

                ; --------------------------------------
                ; Print decimal digits
                ; --------------------------------------

                ; 10^4: 10,000
                ; --------------------------------------
@@__pow4:       MVII    #.lzero_even,           R1      ; Prep GROM character.
                XORR    R3,     R1                      ; Mix in the STIC colors.
                MVII    #10000, R2

@@__d_10_4:     ADDR    R5,     R1
                SUBR    R2,     R0
                BC      @@__d_10_4
                MVO@    R1,     R4                      ; Output to BACKTAB screen buffer.

                ; 10^3: 1,000
                ; --------------------------------------
@@__pow3:       MVII    #.lzero_odd,            R1      ; Prep GROM character.
                XORR    R3,     R1                      ; Mix in the STIC colors.
                MVII    #1000,  R2

@@__d_10_3:     SUBR    R5,     R1
                ADDR    R2,     R0
                BNC     @@__d_10_3
                MVO@    R1,     R4                      ; Output to BACKTAB screen buffer.

                ; 10^2: 100
                ; --------------------------------------
@@__pow2:       MVII    #.lzero_even,           R1      ; Prep GROM character.
                XORR    R3,     R1                      ; Mix in the STIC colors.
                MVII    #100,   R2

@@__d_10_2:     ADDR    R5,     R1
                SUBR    R2,     R0
                BC      @@__d_10_2
                MVO@    R1,     R4                      ; Output to BACKTAB screen buffer.

                ; 10^1: 10
                ; --------------------------------------
@@__pow1:       MVII    #.lzero_odd,            R1      ; Prep GROM character.
                XORR    R3,     R1                      ; Mix in the STIC colors.
                MVII    #10,    R2

@@__d_10_1:     SUBR    R5,     R1
                ADDR    R2,     R0
                BNC     @@__d_10_1
                MVO@    R1,     R4                      ; Output to BACKTAB screen buffer.

                ; 10^0: 1
                ; --------------------------------------
@@__pow0:       ADDI    #.digit_base,           R0      ; Prep GROM character.
                SLL     R0,     2                       ; \
                SLL     R0,     1                       ;  > chr = ((chr << 3) ^ format);
                XORR    R3,     R0                      ; /
                MVO@    R0,     R4                      ; Output to BACKTAB screen buffer.

                ; All done!
                ; --------------------------------------
                RETURN

@@____size:     EQU     ($ - PRNUM16)
                ENDP

;; ======================================================================== ;;
;;  EOF: romseg-bs.mac                                                      ;;
;; ======================================================================== ;;

    ENDI

    IF intybasic_voice
;;==========================================================================;;
;;  SP0256-AL2 Allophones						   ;;
;;									  ;;
;;  This file contains the allophone set that was obtained from an	  ;;
;;  SP0256-AL2.  It is being provided for your convenience.		 ;;
;;									  ;;
;;  The directory "al2" contains a series of assembly files, each one       ;;
;;  containing a single allophone.  This series of files may be useful in   ;;
;;  situations where space is at a premium.				 ;;
;;									  ;;
;;  Consult the Archer SP0256-AL2 documentation (under doc/programming)     ;;
;;  for more information about SP0256-AL2's allophone library.	      ;;
;;									  ;;
;; ------------------------------------------------------------------------ ;;
;;									  ;;
;;  Copyright information:						  ;;
;;									  ;;
;;  The allophone data below was extracted from the SP0256-AL2 ROM image.   ;;
;;  The SP0256-AL2 allophones are NOT in the public domain, nor are they    ;;
;;  placed under the GNU General Public License.  This program is	   ;;
;;  distributed in the hope that it will be useful, but WITHOUT ANY	 ;;
;;  WARRANTY; without even the implied warranty of MERCHANTABILITY or       ;;
;;  FITNESS FOR A PARTICULAR PURPOSE.				       ;;
;;									  ;;
;;  Microchip, Inc. retains the copyright to the data and algorithms	;;
;;  contained in the SP0256-AL2.  This speech data is distributed with      ;;
;;  explicit permission from Microchip, Inc.  All such redistributions      ;;
;;  must retain this notice of copyright.				   ;;
;;									  ;;
;;  No copyright claims are made on this data by the author(s) of SDK1600.  ;;
;;  Please see http://spatula-city.org/~im14u2c/sp0256-al2/ for details.    ;;
;;									  ;;
;;==========================================================================;;

;; ------------------------------------------------------------------------ ;;
_AA:
    DECLE   _AA.end - _AA - 1
    DECLE   $0318, $014C, $016F, $02CE, $03AF, $015F, $01B1, $008E
    DECLE   $0088, $0392, $01EA, $024B, $03AA, $039B, $000F, $0000
_AA.end:  ; 16 decles
;; ------------------------------------------------------------------------ ;;
_AE1:
    DECLE   _AE1.end - _AE1 - 1
    DECLE   $0118, $038E, $016E, $01FC, $0149, $0043, $026F, $036E
    DECLE   $01CC, $0005, $0000
_AE1.end:  ; 11 decles
;; ------------------------------------------------------------------------ ;;
_AO:
    DECLE   _AO.end - _AO - 1
    DECLE   $0018, $010E, $016F, $0225, $00C6, $02C4, $030F, $0160
    DECLE   $024B, $0005, $0000
_AO.end:  ; 11 decles
;; ------------------------------------------------------------------------ ;;
_AR:
    DECLE   _AR.end - _AR - 1
    DECLE   $0218, $010C, $016E, $001E, $000B, $0091, $032F, $00DE
    DECLE   $018B, $0095, $0003, $0238, $0027, $01E0, $03E8, $0090
    DECLE   $0003, $01C7, $0020, $03DE, $0100, $0190, $01CA, $02AB
    DECLE   $00B7, $004A, $0386, $0100, $0144, $02B6, $0024, $0320
    DECLE   $0011, $0041, $01DF, $0316, $014C, $016E, $001E, $00C4
    DECLE   $02B2, $031E, $0264, $02AA, $019D, $01BE, $000B, $00F0
    DECLE   $006A, $01CE, $00D6, $015B, $03B5, $03E4, $0000, $0380
    DECLE   $0007, $0312, $03E8, $030C, $016D, $02EE, $0085, $03C2
    DECLE   $03EC, $0283, $024A, $0005, $0000
_AR.end:  ; 69 decles
;; ------------------------------------------------------------------------ ;;
_AW:
    DECLE   _AW.end - _AW - 1
    DECLE   $0010, $01CE, $016E, $02BE, $0375, $034F, $0220, $0290
    DECLE   $008A, $026D, $013F, $01D5, $0316, $029F, $02E2, $018A
    DECLE   $0170, $0035, $00BD, $0000, $0000
_AW.end:  ; 21 decles
;; ------------------------------------------------------------------------ ;;
_AX:
    DECLE   _AX.end - _AX - 1
    DECLE   $0218, $02CD, $016F, $02F5, $0386, $00C2, $00CD, $0094
    DECLE   $010C, $0005, $0000
_AX.end:  ; 11 decles
;; ------------------------------------------------------------------------ ;;
_AY:
    DECLE   _AY.end - _AY - 1
    DECLE   $0110, $038C, $016E, $03B7, $03B3, $02AF, $0221, $009E
    DECLE   $01AA, $01B3, $00BF, $02E7, $025B, $0354, $00DA, $017F
    DECLE   $018A, $03F3, $00AF, $02D5, $0356, $027F, $017A, $01FB
    DECLE   $011E, $01B9, $03E5, $029F, $025A, $0076, $0148, $0124
    DECLE   $003D, $0000
_AY.end:  ; 34 decles
;; ------------------------------------------------------------------------ ;;
_BB1:
    DECLE   _BB1.end - _BB1 - 1
    DECLE   $0318, $004C, $016C, $00FB, $00C7, $0144, $002E, $030C
    DECLE   $010E, $018C, $01DC, $00AB, $00C9, $0268, $01F7, $021D
    DECLE   $01B3, $0098, $0000
_BB1.end:  ; 19 decles
;; ------------------------------------------------------------------------ ;;
_BB2:
    DECLE   _BB2.end - _BB2 - 1
    DECLE   $00F4, $0046, $0062, $0200, $0221, $03E4, $0087, $016F
    DECLE   $02A6, $02B7, $0212, $0326, $0368, $01BF, $0338, $0196
    DECLE   $0002
_BB2.end:  ; 17 decles
;; ------------------------------------------------------------------------ ;;
_CH:
    DECLE   _CH.end - _CH - 1
    DECLE   $00F5, $0146, $0052, $0000, $032A, $0049, $0032, $02F2
    DECLE   $02A5, $0000, $026D, $0119, $0124, $00F6, $0000
_CH.end:  ; 15 decles
;; ------------------------------------------------------------------------ ;;
_DD1:
    DECLE   _DD1.end - _DD1 - 1
    DECLE   $0318, $034C, $016E, $0397, $01B9, $0020, $02B1, $008E
    DECLE   $0349, $0291, $01D8, $0072, $0000
_DD1.end:  ; 13 decles
;; ------------------------------------------------------------------------ ;;
_DD2:
    DECLE   _DD2.end - _DD2 - 1
    DECLE   $00F4, $00C6, $00F2, $0000, $0129, $00A6, $0246, $01F3
    DECLE   $02C6, $02B7, $028E, $0064, $0362, $01CF, $0379, $01D5
    DECLE   $0002
_DD2.end:  ; 17 decles
;; ------------------------------------------------------------------------ ;;
_DH1:
    DECLE   _DH1.end - _DH1 - 1
    DECLE   $0018, $034F, $016D, $030B, $0306, $0363, $017E, $006A
    DECLE   $0164, $019E, $01DA, $00CB, $00E8, $027A, $03E8, $01D7
    DECLE   $0173, $00A1, $0000
_DH1.end:  ; 19 decles
;; ------------------------------------------------------------------------ ;;
_DH2:
    DECLE   _DH2.end - _DH2 - 1
    DECLE   $0119, $034C, $016D, $030B, $0306, $0363, $017E, $006A
    DECLE   $0164, $019E, $01DA, $00CB, $00E8, $027A, $03E8, $01D7
    DECLE   $0173, $00A1, $0000
_DH2.end:  ; 19 decles
;; ------------------------------------------------------------------------ ;;
_EH:
    DECLE   _EH.end - _EH - 1
    DECLE   $0218, $02CD, $016F, $0105, $014B, $0224, $02CF, $0274
    DECLE   $014C, $0005, $0000
_EH.end:  ; 11 decles
;; ------------------------------------------------------------------------ ;;
_EL:
    DECLE   _EL.end - _EL - 1
    DECLE   $0118, $038D, $016E, $011C, $008B, $03D2, $030F, $0262
    DECLE   $006C, $019D, $01CC, $022B, $0170, $0078, $03FE, $0018
    DECLE   $0183, $03A3, $010D, $016E, $012E, $00C6, $00C3, $0300
    DECLE   $0060, $000D, $0005, $0000
_EL.end:  ; 28 decles
;; ------------------------------------------------------------------------ ;;
_ER1:
    DECLE   _ER1.end - _ER1 - 1
    DECLE   $0118, $034C, $016E, $001C, $0089, $01C3, $034E, $03E6
    DECLE   $00AB, $0095, $0001, $0000, $03FC, $0381, $0000, $0188
    DECLE   $01DA, $00CB, $00E7, $0048, $03A6, $0244, $016C, $01A8
    DECLE   $03E4, $0000, $0002, $0001, $00FC, $01DA, $02E4, $0000
    DECLE   $0002, $0008, $0200, $0217, $0164, $0000, $000E, $0038
    DECLE   $0014, $01EA, $0264, $0000, $0002, $0048, $01EC, $02F1
    DECLE   $03CC, $016D, $021E, $0048, $00C2, $034E, $036A, $000D
    DECLE   $008D, $000B, $0200, $0047, $0022, $03A8, $0000, $0000
_ER1.end:  ; 64 decles
;; ------------------------------------------------------------------------ ;;
_ER2:
    DECLE   _ER2.end - _ER2 - 1
    DECLE   $0218, $034C, $016E, $001C, $0089, $01C3, $034E, $03E6
    DECLE   $00AB, $0095, $0001, $0000, $03FC, $0381, $0000, $0190
    DECLE   $01D8, $00CB, $00E7, $0058, $01A6, $0244, $0164, $02A9
    DECLE   $0024, $0000, $0000, $0007, $0201, $02F8, $02E4, $0000
    DECLE   $0002, $0001, $00FC, $02DA, $0024, $0000, $0002, $0008
    DECLE   $0200, $0217, $0024, $0000, $000E, $0038, $0014, $03EA
    DECLE   $03A4, $0000, $0002, $0048, $01EC, $03F1, $038C, $016D
    DECLE   $021E, $0048, $00C2, $034E, $036A, $000D, $009D, $0003
    DECLE   $0200, $0047, $0022, $03A8, $0000, $0000
_ER2.end:  ; 70 decles
;; ------------------------------------------------------------------------ ;;
_EY:
    DECLE   _EY.end - _EY - 1
    DECLE   $0310, $038C, $016E, $02A7, $00BB, $0160, $0290, $0094
    DECLE   $01CA, $03A9, $00C1, $02D7, $015B, $01D4, $03CE, $02FF
    DECLE   $00EA, $03E7, $0041, $0277, $025B, $0355, $03C9, $0103
    DECLE   $02EA, $03E4, $003F, $0000
_EY.end:  ; 28 decles
;; ------------------------------------------------------------------------ ;;
_FF:
    DECLE   _FF.end - _FF - 1
    DECLE   $0119, $03C8, $0000, $00A7, $0094, $0138, $01C6, $0000
_FF.end:  ; 8 decles
;; ------------------------------------------------------------------------ ;;
_GG1:
    DECLE   _GG1.end - _GG1 - 1
    DECLE   $00F4, $00C6, $00C2, $0200, $0015, $03FE, $0283, $01FD
    DECLE   $01E6, $00B7, $030A, $0364, $0331, $017F, $033D, $0215
    DECLE   $0002
_GG1.end:  ; 17 decles
;; ------------------------------------------------------------------------ ;;
_GG2:
    DECLE   _GG2.end - _GG2 - 1
    DECLE   $00F4, $0106, $0072, $0300, $0021, $0308, $0039, $0173
    DECLE   $00C6, $00B7, $037E, $03A3, $0319, $0177, $0036, $0217
    DECLE   $0002
_GG2.end:  ; 17 decles
;; ------------------------------------------------------------------------ ;;
_GG3:
    DECLE   _GG3.end - _GG3 - 1
    DECLE   $00F8, $0146, $00F2, $0100, $0132, $03A8, $0055, $01F5
    DECLE   $00A6, $02B7, $0291, $0326, $0368, $0167, $023A, $01C6
    DECLE   $0002
_GG3.end:  ; 17 decles
;; ------------------------------------------------------------------------ ;;
_HH1:
    DECLE   _HH1.end - _HH1 - 1
    DECLE   $0218, $01C9, $0000, $0095, $0127, $0060, $01D6, $0213
    DECLE   $0002, $01AE, $033E, $01A0, $03C4, $0122, $0001, $0218
    DECLE   $01E4, $03FD, $0019, $0000
_HH1.end:  ; 20 decles
;; ------------------------------------------------------------------------ ;;
_HH2:
    DECLE   _HH2.end - _HH2 - 1
    DECLE   $0218, $00CB, $0000, $0086, $000F, $0240, $0182, $031A
    DECLE   $02DB, $0008, $0293, $0067, $00BD, $01E0, $0092, $000C
    DECLE   $0000
_HH2.end:  ; 17 decles
;; ------------------------------------------------------------------------ ;;
_IH:
    DECLE   _IH.end - _IH - 1
    DECLE   $0118, $02CD, $016F, $0205, $0144, $02C3, $00FE, $031A
    DECLE   $000D, $0005, $0000
_IH.end:  ; 11 decles
;; ------------------------------------------------------------------------ ;;
_IY:
    DECLE   _IY.end - _IY - 1
    DECLE   $0318, $02CC, $016F, $0008, $030B, $01C3, $0330, $0178
    DECLE   $002B, $019D, $01F6, $018B, $01E1, $0010, $020D, $0358
    DECLE   $015F, $02A4, $02CC, $016F, $0109, $030B, $0193, $0320
    DECLE   $017A, $034C, $009C, $0017, $0001, $0200, $03C1, $0020
    DECLE   $00A7, $001D, $0001, $0104, $003D, $0040, $01A7, $01CA
    DECLE   $018B, $0160, $0078, $01F6, $0343, $01C7, $0090, $0000
_IY.end:  ; 48 decles
;; ------------------------------------------------------------------------ ;;
_JH:
    DECLE   _JH.end - _JH - 1
    DECLE   $0018, $0149, $0001, $00A4, $0321, $0180, $01F4, $039A
    DECLE   $02DC, $023C, $011A, $0047, $0200, $0001, $018E, $034E
    DECLE   $0394, $0356, $02C1, $010C, $03FD, $0129, $00B7, $01BA
    DECLE   $0000
_JH.end:  ; 25 decles
;; ------------------------------------------------------------------------ ;;
_KK1:
    DECLE   _KK1.end - _KK1 - 1
    DECLE   $00F4, $00C6, $00D2, $0000, $023A, $03E0, $02D1, $02E5
    DECLE   $0184, $0200, $0041, $0210, $0188, $00C5, $0000
_KK1.end:  ; 15 decles
;; ------------------------------------------------------------------------ ;;
_KK2:
    DECLE   _KK2.end - _KK2 - 1
    DECLE   $021D, $023C, $0211, $003C, $0180, $024D, $0008, $032B
    DECLE   $025B, $002D, $01DC, $01E3, $007A, $0000
_KK2.end:  ; 14 decles
;; ------------------------------------------------------------------------ ;;
_KK3:
    DECLE   _KK3.end - _KK3 - 1
    DECLE   $00F7, $0046, $01D2, $0300, $0131, $006C, $006E, $00F1
    DECLE   $00E4, $0000, $025A, $010D, $0110, $01F9, $014A, $0001
    DECLE   $00B5, $01A2, $00D8, $01CE, $0000
_KK3.end:  ; 21 decles
;; ------------------------------------------------------------------------ ;;
_LL:
    DECLE   _LL.end - _LL - 1
    DECLE   $0318, $038C, $016D, $029E, $0333, $0260, $0221, $0294
    DECLE   $01C4, $0299, $025A, $00E6, $014C, $012C, $0031, $0000
_LL.end:  ; 16 decles
;; ------------------------------------------------------------------------ ;;
_MM:
    DECLE   _MM.end - _MM - 1
    DECLE   $0210, $034D, $016D, $03F5, $00B0, $002E, $0220, $0290
    DECLE   $03CE, $02B6, $03AA, $00F3, $00CF, $015D, $016E, $0000
_MM.end:  ; 16 decles
;; ------------------------------------------------------------------------ ;;
_NG1:
    DECLE   _NG1.end - _NG1 - 1
    DECLE   $0118, $03CD, $016E, $00DC, $032F, $01BF, $01E0, $0116
    DECLE   $02AB, $029A, $0358, $01DB, $015B, $01A7, $02FD, $02B1
    DECLE   $03D2, $0356, $0000
_NG1.end:  ; 19 decles
;; ------------------------------------------------------------------------ ;;
_NN1:
    DECLE   _NN1.end - _NN1 - 1
    DECLE   $0318, $03CD, $016C, $0203, $0306, $03C3, $015F, $0270
    DECLE   $002A, $009D, $000D, $0248, $01B4, $0120, $01E1, $00C8
    DECLE   $0003, $0040, $0000, $0080, $015F, $0006, $0000
_NN1.end:  ; 23 decles
;; ------------------------------------------------------------------------ ;;
_NN2:
    DECLE   _NN2.end - _NN2 - 1
    DECLE   $0018, $034D, $016D, $0203, $0306, $03C3, $015F, $0270
    DECLE   $002A, $0095, $0003, $0248, $01B4, $0120, $01E1, $0090
    DECLE   $000B, $0040, $0000, $0080, $015F, $019E, $01F6, $028B
    DECLE   $00E0, $0266, $03F6, $01D8, $0143, $01A8, $0024, $00C0
    DECLE   $0080, $0000, $01E6, $0321, $0024, $0260, $000A, $0008
    DECLE   $03FE, $0000, $0000
_NN2.end:  ; 43 decles
;; ------------------------------------------------------------------------ ;;
_OR2:
    DECLE   _OR2.end - _OR2 - 1
    DECLE   $0218, $018C, $016D, $02A6, $03AB, $004F, $0301, $0390
    DECLE   $02EA, $0289, $0228, $0356, $01CF, $02D5, $0135, $007D
    DECLE   $02B5, $02AF, $024A, $02E2, $0153, $0167, $0333, $02A9
    DECLE   $02B3, $039A, $0351, $0147, $03CD, $0339, $02DA, $0000
_OR2.end:  ; 32 decles
;; ------------------------------------------------------------------------ ;;
_OW:
    DECLE   _OW.end - _OW - 1
    DECLE   $0310, $034C, $016E, $02AE, $03B1, $00CF, $0304, $0192
    DECLE   $018A, $022B, $0041, $0277, $015B, $0395, $03D1, $0082
    DECLE   $03CE, $00B6, $03BB, $02DA, $0000
_OW.end:  ; 21 decles
;; ------------------------------------------------------------------------ ;;
_OY:
    DECLE   _OY.end - _OY - 1
    DECLE   $0310, $014C, $016E, $02A6, $03AF, $00CF, $0304, $0192
    DECLE   $03CA, $01A8, $007F, $0155, $02B4, $027F, $00E2, $036A
    DECLE   $031F, $035D, $0116, $01D5, $02F4, $025F, $033A, $038A
    DECLE   $014F, $01B5, $03D5, $0297, $02DA, $03F2, $0167, $0124
    DECLE   $03FB, $0001
_OY.end:  ; 34 decles
;; ------------------------------------------------------------------------ ;;
_PA1:
    DECLE   _PA1.end - _PA1 - 1
    DECLE   $00F1, $0000
_PA1.end:  ; 2 decles
;; ------------------------------------------------------------------------ ;;
_PA2:
    DECLE   _PA2.end - _PA2 - 1
    DECLE   $00F4, $0000
_PA2.end:  ; 2 decles
;; ------------------------------------------------------------------------ ;;
_PA3:
    DECLE   _PA3.end - _PA3 - 1
    DECLE   $00F7, $0000
_PA3.end:  ; 2 decles
;; ------------------------------------------------------------------------ ;;
_PA4:
    DECLE   _PA4.end - _PA4 - 1
    DECLE   $00FF, $0000
_PA4.end:  ; 2 decles
;; ------------------------------------------------------------------------ ;;
_PA5:
    DECLE   _PA5.end - _PA5 - 1
    DECLE   $031D, $003F, $0000
_PA5.end:  ; 3 decles
;; ------------------------------------------------------------------------ ;;
_PP:
    DECLE   _PP.end - _PP - 1
    DECLE   $00FD, $0106, $0052, $0000, $022A, $03A5, $0277, $035F
    DECLE   $0184, $0000, $0055, $0391, $00EB, $00CF, $0000
_PP.end:  ; 15 decles
;; ------------------------------------------------------------------------ ;;
_RR1:
    DECLE   _RR1.end - _RR1 - 1
    DECLE   $0118, $01CD, $016C, $029E, $0171, $038E, $01E0, $0190
    DECLE   $0245, $0299, $01AA, $02E2, $01C7, $02DE, $0125, $00B5
    DECLE   $02C5, $028F, $024E, $035E, $01CB, $02EC, $0005, $0000
_RR1.end:  ; 24 decles
;; ------------------------------------------------------------------------ ;;
_RR2:
    DECLE   _RR2.end - _RR2 - 1
    DECLE   $0218, $03CC, $016C, $030C, $02C8, $0393, $02CD, $025E
    DECLE   $008A, $019D, $01AC, $02CB, $00BE, $0046, $017E, $01C2
    DECLE   $0174, $00A1, $01E5, $00E0, $010E, $0007, $0313, $0017
    DECLE   $0000
_RR2.end:  ; 25 decles
;; ------------------------------------------------------------------------ ;;
_SH:
    DECLE   _SH.end - _SH - 1
    DECLE   $0218, $0109, $0000, $007A, $0187, $02E0, $03F6, $0311
    DECLE   $0002, $0126, $0242, $0161, $03E9, $0219, $016C, $0300
    DECLE   $0013, $0045, $0124, $0005, $024C, $005C, $0182, $03C2
    DECLE   $0001
_SH.end:  ; 25 decles
;; ------------------------------------------------------------------------ ;;
_SS:
    DECLE   _SS.end - _SS - 1
    DECLE   $0218, $01CA, $0001, $0128, $001C, $0149, $01C6, $0000
_SS.end:  ; 8 decles
;; ------------------------------------------------------------------------ ;;
_TH:
    DECLE   _TH.end - _TH - 1
    DECLE   $0019, $0349, $0000, $00C6, $0212, $01D8, $01CA, $0000
_TH.end:  ; 8 decles
;; ------------------------------------------------------------------------ ;;
_TT1:
    DECLE   _TT1.end - _TT1 - 1
    DECLE   $00F6, $0046, $0142, $0100, $0042, $0088, $027E, $02EF
    DECLE   $01A4, $0200, $0049, $0290, $00FC, $00E8, $0000
_TT1.end:  ; 15 decles
;; ------------------------------------------------------------------------ ;;
_TT2:
    DECLE   _TT2.end - _TT2 - 1
    DECLE   $00F5, $00C6, $01D2, $0100, $0335, $00E9, $0042, $027A
    DECLE   $02A4, $0000, $0062, $01D1, $014C, $03EA, $02EC, $01E0
    DECLE   $0007, $03A7, $0000
_TT2.end:  ; 19 decles
;; ------------------------------------------------------------------------ ;;
_UH:
    DECLE   _UH.end - _UH - 1
    DECLE   $0018, $034E, $016E, $01FF, $0349, $00D2, $003C, $030C
    DECLE   $008B, $0005, $0000
_UH.end:  ; 11 decles
;; ------------------------------------------------------------------------ ;;
_UW1:
    DECLE   _UW1.end - _UW1 - 1
    DECLE   $0318, $014C, $016F, $029E, $03BD, $03BD, $0271, $0212
    DECLE   $0325, $0291, $016A, $027B, $014A, $03B4, $0133, $0001
_UW1.end:  ; 16 decles
;; ------------------------------------------------------------------------ ;;
_UW2:
    DECLE   _UW2.end - _UW2 - 1
    DECLE   $0018, $034E, $016E, $02F6, $0107, $02C2, $006D, $0090
    DECLE   $03AC, $01A4, $01DC, $03AB, $0128, $0076, $03E6, $0119
    DECLE   $014F, $03A6, $03A5, $0020, $0090, $0001, $02EE, $00BB
    DECLE   $0000
_UW2.end:  ; 25 decles
;; ------------------------------------------------------------------------ ;;
_VV:
    DECLE   _VV.end - _VV - 1
    DECLE   $0218, $030D, $016C, $010B, $010B, $0095, $034F, $03E4
    DECLE   $0108, $01B5, $01BE, $028B, $0160, $00AA, $03E4, $0106
    DECLE   $00EB, $02DE, $014C, $016E, $00F6, $0107, $00D2, $00CD
    DECLE   $0296, $00E4, $0006, $0000
_VV.end:  ; 28 decles
;; ------------------------------------------------------------------------ ;;
_WH:
    DECLE   _WH.end - _WH - 1
    DECLE   $0218, $00C9, $0000, $0084, $038E, $0147, $03A4, $0195
    DECLE   $0000, $012E, $0118, $0150, $02D1, $0232, $01B7, $03F1
    DECLE   $0237, $01C8, $03B1, $0227, $01AE, $0254, $0329, $032D
    DECLE   $01BF, $0169, $019A, $0307, $0181, $028D, $0000
_WH.end:  ; 31 decles
;; ------------------------------------------------------------------------ ;;
_WW:
    DECLE   _WW.end - _WW - 1
    DECLE   $0118, $034D, $016C, $00FA, $02C7, $0072, $03CC, $0109
    DECLE   $000B, $01AD, $019E, $016B, $0130, $0278, $01F8, $0314
    DECLE   $017E, $029E, $014D, $016D, $0205, $0147, $02E2, $001A
    DECLE   $010A, $026E, $0004, $0000
_WW.end:  ; 28 decles
;; ------------------------------------------------------------------------ ;;
_XR2:
    DECLE   _XR2.end - _XR2 - 1
    DECLE   $0318, $034C, $016E, $02A6, $03BB, $002F, $0290, $008E
    DECLE   $004B, $0392, $01DA, $024B, $013A, $01DA, $012F, $00B5
    DECLE   $02E5, $0297, $02DC, $0372, $014B, $016D, $0377, $00E7
    DECLE   $0376, $038A, $01CE, $026B, $02FA, $01AA, $011E, $0071
    DECLE   $00D5, $0297, $02BC, $02EA, $01C7, $02D7, $0135, $0155
    DECLE   $01DD, $0007, $0000
_XR2.end:  ; 43 decles
;; ------------------------------------------------------------------------ ;;
_YR:
    DECLE   _YR.end - _YR - 1
    DECLE   $0318, $03CC, $016E, $0197, $00FD, $0130, $0270, $0094
    DECLE   $0328, $0291, $0168, $007E, $01CC, $02F5, $0125, $02B5
    DECLE   $00F4, $0298, $01DA, $03F6, $0153, $0126, $03B9, $00AB
    DECLE   $0293, $03DB, $0175, $01B9, $0001
_YR.end:  ; 29 decles
;; ------------------------------------------------------------------------ ;;
_YY1:
    DECLE   _YY1.end - _YY1 - 1
    DECLE   $0318, $01CC, $016E, $0015, $00CB, $0263, $0320, $0078
    DECLE   $01CE, $0094, $001F, $0040, $0320, $03BF, $0230, $00A7
    DECLE   $000F, $01FE, $03FC, $01E2, $00D0, $0089, $000F, $0248
    DECLE   $032B, $03FD, $01CF, $0001, $0000
_YY1.end:  ; 29 decles
;; ------------------------------------------------------------------------ ;;
_YY2:
    DECLE   _YY2.end - _YY2 - 1
    DECLE   $0318, $01CC, $016E, $0015, $00CB, $0263, $0320, $0078
    DECLE   $01CE, $0094, $001F, $0040, $0320, $03BF, $0230, $00A7
    DECLE   $000F, $01FE, $03FC, $01E2, $00D0, $0089, $000F, $0248
    DECLE   $032B, $03FD, $01CF, $0199, $01EE, $008B, $0161, $0232
    DECLE   $0004, $0318, $01A7, $0198, $0124, $03E0, $0001, $0001
    DECLE   $030F, $0027, $0000
_YY2.end:  ; 43 decles
;; ------------------------------------------------------------------------ ;;
_ZH:
    DECLE   _ZH.end - _ZH - 1
    DECLE   $0310, $014D, $016E, $00C3, $03B9, $01BF, $0241, $0012
    DECLE   $0163, $00E1, $0000, $0080, $0084, $023F, $003F, $0000
_ZH.end:  ; 16 decles
;; ------------------------------------------------------------------------ ;;
_ZZ:
    DECLE   _ZZ.end - _ZZ - 1
    DECLE   $0218, $010D, $016F, $0225, $0351, $00B5, $02A0, $02EE
    DECLE   $00E9, $014D, $002C, $0360, $0008, $00EC, $004C, $0342
    DECLE   $03D4, $0156, $0052, $0131, $0008, $03B0, $01BE, $0172
    DECLE   $0000
_ZZ.end:  ; 25 decles

;;==========================================================================;;
;;									  ;;
;;  Copyright information:						  ;;
;;									  ;;
;;  The above allophone data was extracted from the SP0256-AL2 ROM image.   ;;
;;  The SP0256-AL2 allophones are NOT in the public domain, nor are they    ;;
;;  placed under the GNU General Public License.  This program is	   ;;
;;  distributed in the hope that it will be useful, but WITHOUT ANY	 ;;
;;  WARRANTY; without even the implied warranty of MERCHANTABILITY or       ;;
;;  FITNESS FOR A PARTICULAR PURPOSE.				       ;;
;;									  ;;
;;  Microchip, Inc. retains the copyright to the data and algorithms	;;
;;  contained in the SP0256-AL2.  This speech data is distributed with      ;;
;;  explicit permission from Microchip, Inc.  All such redistributions      ;;
;;  must retain this notice of copyright.				   ;;
;;									  ;;
;;  No copyright claims are made on this data by the author(s) of SDK1600.  ;;
;;  Please see http://spatula-city.org/~im14u2c/sp0256-al2/ for details.    ;;
;;									  ;;
;;==========================================================================;;

;* ======================================================================== *;
;*  These routines are placed into the public domain by their author.  All  *;
;*  copyright rights are hereby relinquished on the routines and data in    *;
;*  this file.  -- Joseph Zbiciak, 2008				     *;
;* ======================================================================== *;

;; ======================================================================== ;;
;;  INTELLIVOICE DRIVER ROUTINES					    ;;
;;  Written in 2002 by Joe Zbiciak <intvnut AT gmail.com>		   ;;
;;  http://spatula-city.org/~im14u2c/intv/				  ;;
;; ======================================================================== ;;

;; ======================================================================== ;;
;;  GLOBAL VARIABLES USED BY THESE ROUTINES				 ;;
;;									  ;;
;;  Note that some of these routines may use one or more global variables.  ;;
;;  If you use these routines, you will need to allocate the appropriate    ;;
;;  space in either 16-bit or 8-bit memory as appropriate.  Each global     ;;
;;  variable is listed with the routines which use it and the required      ;;
;;  memory width.							   ;;
;;									  ;;
;;  Example declarations for these routines are shown below, commented out. ;;
;;  You should uncomment these and add them to your program to make use of  ;;
;;  the routine that needs them.  Make sure to assign these variables to    ;;
;;  locations that aren't used for anything else.			   ;;
;; ======================================================================== ;;

			; Used by       Req'd Width     Description
			;-----------------------------------------------------
;IV.QH      EQU $110    ; IV_xxx	8-bit	   Voice queue head
;IV.QT      EQU $111    ; IV_xxx	8-bit	   Voice queue tail
;IV.Q       EQU $112    ; IV_xxx	8-bit	   Voice queue  (8 bytes)
;IV.FLEN    EQU $11A    ; IV_xxx	8-bit	   Length of FIFO data
;IV.FPTR    EQU $320    ; IV_xxx	16-bit	  Current FIFO ptr.
;IV.PPTR    EQU $321    ; IV_xxx	16-bit	  Current Phrase ptr.

;; ======================================================================== ;;
;;  MEMORY USAGE							    ;;
;;									  ;;
;;  These routines implement a queue of "pending phrases" that will be      ;;
;;  played by the Intellivoice.  The user calls IV_PLAY to enqueue a	;;
;;  phrase number.  Phrase numbers indicate either a RESROM sample or       ;;
;;  a compiled in phrase to be spoken.				      ;;
;;									  ;;
;;  The user must compose an "IV_PHRASE_TBL", which is composed of	  ;;
;;  pointers to phrases to be spoken.  Phrases are strings of pointers      ;;
;;  and RESROM triggers, terminated by a NUL.			       ;;
;;									  ;;
;;  Phrase numbers 1 through 42 are RESROM samples.  Phrase numbers	 ;;
;;  43 through 255 index into the IV_PHRASE_TBL.			    ;;
;;									  ;;
;;  SPECIAL NOTES							   ;;
;;									  ;;
;;  Bit 7 of IV.QH and IV.QT is used to denote whether the Intellivoice     ;;
;;  is present.  If Intellivoice is present, this bit is clear.	     ;;
;;									  ;;
;;  Bit 6 of IV.QT is used to denote that we still need to do an ALD $00    ;;
;;  for FIFO'd voice data.						  ;;
;; ======================================================================== ;;
	    

;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_INIT     Initialize the Intellivoice			     ;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      15-Sep-2002 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_INIT						      ;;
;;      R5      Return address					      ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;      R0      0 if Intellivoice found, -1 if not.			 ;;
;;									  ;;
;;  DESCRIPTION							     ;;
;;      Resets Intellivoice, determines if it is actually there, and	;;
;;      then initializes the IV structure.				  ;;
;; ------------------------------------------------------------------------ ;;
;;		   Copyright (c) 2002, Joseph Zbiciak		     ;;
;; ======================================================================== ;;

IV_INIT     PROC
	    MVII    #$0400, R0	  ;
	    MVO     R0,     $0081       ; Reset the Intellivoice

	    MVI     $0081,  R0	  ; \
	    RLC     R0,     2	   ;  |-- See if we detect Intellivoice
	    BOV     @@no_ivoice	 ; /    once we've reset it.

	    CLRR    R0		  ; 
	    MVO     R0,     IV.FPTR     ; No data for FIFO
	    MVO     R0,     IV.PPTR     ; No phrase being spoken
	    MVO     R0,     IV.QH       ; Clear our queue
	    MVO     R0,     IV.QT       ; Clear our queue
	    JR      R5		  ; Done!

@@no_ivoice:
	    CLRR    R0
	    MVO     R0,     IV.FPTR     ; No data for FIFO
	    MVO     R0,     IV.PPTR     ; No phrase being spoken
	    DECR    R0
	    MVO     R0,     IV.QH       ; Set queue to -1 ("No Intellivoice")
	    MVO     R0,     IV.QT       ; Set queue to -1 ("No Intellivoice")
;	    JR      R5		 ; Done!
	    B       _wait	       ; Special for IntyBASIC!
	    ENDP

;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_ISR      Interrupt service routine to feed Intellivoice	  ;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      15-Sep-2002 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_ISR						       ;;
;;      R5      Return address					      ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;      R0, R1, R4 trashed.						 ;;
;;									  ;;
;;  NOTES								   ;;
;;      Call this from your main interrupt service routine.		 ;;
;; ------------------------------------------------------------------------ ;;
;;		   Copyright (c) 2002, Joseph Zbiciak		     ;;
;; ======================================================================== ;;
IV_ISR      PROC
	    ;; ------------------------------------------------------------ ;;
	    ;;  Check for Intellivoice.  Leave if none present.	     ;;
	    ;; ------------------------------------------------------------ ;;
	    MVI     IV.QT,  R1	  ; Get queue tail
	    SWAP    R1,     2
	    BPL     @@ok		; Bit 7 set? If yes: No Intellivoice
@@ald_busy:
@@leave     JR      R5		  ; Exit if no Intellivoice.

     
	    ;; ------------------------------------------------------------ ;;
	    ;;  Check to see if we pump samples into the FIFO.
	    ;; ------------------------------------------------------------ ;;
@@ok:       MVI     IV.FPTR, R4	 ; Get FIFO data pointer
	    TSTR    R4		  ; is it zero?
	    BEQ     @@no_fifodata       ; Yes:  No data for FIFO.
@@fifo_fill:
	    MVI     $0081,  R0	  ; Read speech FIFO ready bit
	    SLLC    R0,     1	   ; 
	    BC      @@fifo_busy     

	    MVI@    R4,     R0	  ; Get next word
	    MVO     R0,     $0081       ; write it to the FIFO

	    MVI     IV.FLEN, R0	 ;\
	    DECR    R0		  ; |-- Decrement our FIFO'd data length
	    MVO     R0,     IV.FLEN     ;/
	    BEQ     @@last_fifo	 ; If zero, we're done w/ FIFO
	    MVO     R4,     IV.FPTR     ; Otherwise, save new pointer
	    B       @@fifo_fill	 ; ...and keep trying to load FIFO

@@last_fifo MVO     R0,     IV.FPTR     ; done with FIFO loading.
					; fall into ALD processing.


	    ;; ------------------------------------------------------------ ;;
	    ;;  Try to do an Address Load.  We do this in two settings:     ;;
	    ;;   -- We have no FIFO data to load.			   ;;
	    ;;   -- We've loaded as much FIFO data as we can, but we	;;
	    ;;      might have an address load command to send for it.      ;;
	    ;; ------------------------------------------------------------ ;;
@@fifo_busy:
@@no_fifodata:
	    MVI     $0080,  R0	  ; Read LRQ bit from ALD register
	    SLLC    R0,     1
	    BNC     @@ald_busy	  ; LRQ is low, meaning we can't ALD.
					; So, leave.

	    ;; ------------------------------------------------------------ ;;
	    ;;  We can do an address load (ALD) on the SP0256.  Give FIFO   ;;
	    ;;  driven ALDs priority, since we already started the FIFO     ;;
	    ;;  load.  The "need ALD" bit is stored in bit 6 of IV.QT.      ;;
	    ;; ------------------------------------------------------------ ;;
	    ANDI    #$40,   R1	  ; Is "Need FIFO ALD" bit set?
	    BEQ     @@no_fifo_ald
	    XOR     IV.QT,  R1	  ;\__ Clear the "Need FIFO ALD" bit.
	    MVO     R1,     IV.QT       ;/
	    CLRR    R1
	    MVO     R1,     $80	 ; Load a 0 into ALD (trigger FIFO rd.)
	    JR      R5		  ; done!

	    ;; ------------------------------------------------------------ ;;
	    ;;  We don't need to ALD on behalf of the FIFO.  So, we grab    ;;
	    ;;  the next thing off our phrase list.			 ;;
	    ;; ------------------------------------------------------------ ;;
@@no_fifo_ald:
	    MVI     IV.PPTR, R4	 ; Get phrase pointer.
	    TSTR    R4		  ; Is it zero?
	    BEQ     @@next_phrase       ; Yes:  Get next phrase from queue.

	    MVI@    R4,     R0
	    TSTR    R0		  ; Is it end of phrase?
	    BNEQ    @@process_phrase    ; !=0:  Go do it.

	    MVO     R0,     IV.PPTR     ; 
@@next_phrase:
	    MVI     IV.QT,  R1	  ; reload queue tail (was trashed above)
	    MOVR    R1,     R0	  ; copy QT to R0 so we can increment it
	    ANDI    #$7,    R1	  ; Mask away flags in queue head
	    CMP     IV.QH,  R1	  ; Is it same as queue tail?
	    BEQ     @@leave	     ; Yes:  No more speech for now.

	    INCR    R0
	    ANDI    #$F7,   R0	  ; mask away the possible 'carry'
	    MVO     R0,     IV.QT       ; save updated queue tail

	    ADDI    #IV.Q,  R1	  ; Index into queue
	    MVI@    R1,     R4	  ; get next value from queue
	    CMPI    #43,    R4	  ; Is it a RESROM or Phrase?
	    BNC     @@play_resrom_r4
@@new_phrase:
;	    ADDI    #IV_PHRASE_TBL - 43, R4 ; Index into phrase table
;	    MVI@    R4,     R4	  ; Read from phrase table
	    MVO     R4,     IV.PPTR
	    JR      R5		  ; we'll get to this phrase next time.

@@play_resrom_r4:
	    MVO     R4,     $0080       ; Just ALD it
	    JR      R5		  ; and leave.

	    ;; ------------------------------------------------------------ ;;
	    ;;  We're in the middle of a phrase, so continue interpreting.  ;;
	    ;; ------------------------------------------------------------ ;;
@@process_phrase:
	    
	    MVO     R4,     IV.PPTR     ; save new phrase pointer
	    CMPI    #43,    R0	  ; Is it a RESROM cue?
	    BC      @@play_fifo	 ; Just ALD it and leave.
@@play_resrom_r0
	    MVO     R0,     $0080       ; Just ALD it
	    JR      R5		  ; and leave.
@@play_fifo:
	    MVI     IV.FPTR,R1	  ; Make sure not to stomp existing FIFO
	    TSTR    R1		  ; data.
	    BEQ     @@new_fifo_ok
	    DECR    R4		  ; Oops, FIFO data still playing,
	    MVO     R4,     IV.PPTR     ; so rewind.
	    JR      R5		  ; and leave.

@@new_fifo_ok:
	    MOVR    R0,     R4	  ;
	    MVI@    R4,     R0	  ; Get chunk length
	    MVO     R0,     IV.FLEN     ; Init FIFO chunk length
	    MVO     R4,     IV.FPTR     ; Init FIFO pointer
	    MVI     IV.QT,  R0	  ;\
	    XORI    #$40,   R0	  ; |- Set "Need ALD" bit in QT
	    MVO     R0,     IV.QT       ;/

  IF 1      ; debug code		;\
	    ANDI    #$40,   R0	  ; |   Debug code:  We should only
	    BNEQ    @@qtok	      ; |-- be here if "Need FIFO ALD" 
	    HLT     ;BUG!!	      ; |   was already clear.	 
@@qtok				  ;/    
  ENDI
	    JR      R5		  ; leave.

	    ENDP


;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_PLAY     Play a voice sample sequence.			   ;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      15-Sep-2002 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_PLAY						      ;;
;;      R5      Invocation record, followed by return address.	      ;;
;;		  1 DECLE    Phrase number to play.		       ;;
;;									  ;;
;;  INPUTS for IV_PLAY.1						    ;;
;;      R0      Address of phrase to play.				  ;;
;;      R5      Return address					      ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;      R0, R1  trashed						     ;;
;;      Z==0    if item not successfully queued.			    ;;
;;      Z==1    if successfully queued.				     ;;
;;									  ;;
;;  NOTES								   ;;
;;      This code will drop phrases if the queue is full.		   ;;
;;      Phrase numbers 1..42 are RESROM samples.  43..255 will index	;;
;;      into the user-supplied IV_PHRASE_TBL.  43 will refer to the	 ;;
;;      first entry, 44 to the second, and so on.  Phrase 0 is undefined.   ;;
;;									  ;;
;; ------------------------------------------------------------------------ ;;
;;		   Copyright (c) 2002, Joseph Zbiciak		     ;;
;; ======================================================================== ;;
IV_PLAY     PROC
	    MVI@    R5,     R0

@@1:	; alternate entry point
	    MVI     IV.QT,  R1	  ; Get queue tail
	    SWAP    R1,     2	   ;\___ Leave if "no Intellivoice"
	    BMI     @@leave	     ;/    bit it set.
@@ok:       
	    DECR    R1		  ;\
	    ANDI    #$7,    R1	  ; |-- See if we still have room
	    CMP     IV.QH,  R1	  ;/
	    BEQ     @@leave	     ; Leave if we're full

@@2:	MVI     IV.QH,  R1	  ; Get our queue head pointer
	    PSHR    R1		  ;\
	    INCR    R1		  ; |
	    ANDI    #$F7,   R1	  ; |-- Increment it, removing
	    MVO     R1,     IV.QH       ; |   carry but preserving flags.
	    PULR    R1		  ;/

	    ADDI    #IV.Q,  R1	  ;\__ Store phrase to queue
	    MVO@    R0,     R1	  ;/

@@leave:    JR      R5		  ; Leave.
	    ENDP

;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_PLAYW    Play a voice sample sequence.  Wait for queue room.     ;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      15-Sep-2002 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_PLAY						      ;;
;;      R5      Invocation record, followed by return address.	      ;;
;;		  1 DECLE    Phrase number to play.		       ;;
;;									  ;;
;;  INPUTS for IV_PLAY.1						    ;;
;;      R0      Address of phrase to play.				  ;;
;;      R5      Return address					      ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;      R0, R1  trashed						     ;;
;;									  ;;
;;  NOTES								   ;;
;;      This code will wait for a queue slot to open if queue is full.      ;;
;;      Phrase numbers 1..42 are RESROM samples.  43..255 will index	;;
;;      into the user-supplied IV_PHRASE_TBL.  43 will refer to the	 ;;
;;      first entry, 44 to the second, and so on.  Phrase 0 is undefined.   ;;
;;									  ;;
;; ------------------------------------------------------------------------ ;;
;;		   Copyright (c) 2002, Joseph Zbiciak		     ;;
;; ======================================================================== ;;
IV_PLAYW    PROC
	    MVI@    R5,     R0

@@1:	; alternate entry point
	    MVI     IV.QT,  R1	  ; Get queue tail
	    SWAP    R1,     2	   ;\___ Leave if "no Intellivoice"
	    BMI     IV_PLAY.leave       ;/    bit it set.
@@ok:       
	    DECR    R1		  ;\
	    ANDI    #$7,    R1	  ; |-- See if we still have room
	    CMP     IV.QH,  R1	  ;/
	    BEQ     @@1		 ; wait for room
	    B       IV_PLAY.2

	    ENDP

;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_HUSH     Flush the speech queue, and hush the Intellivoice.      ;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      02-Feb-2018 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_HUSH						      ;;
;;      None.							       ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;      R0 trashed.							 ;;
;;									  ;;
;;  NOTES								   ;;
;;      Returns via IV_WAIT.						;;
;;									  ;;
;; ======================================================================== ;;
IV_HUSH:    PROC
	    MVI     IV.QH,  R0
	    SWAP    R0,     2
	    BMI     IV_WAIT.leave

	    DIS
	    ;; We can't stop a phrase segment that's being FIFOed down.
	    ;; We need to remember if we've committed to pushing ALD.
	    ;; We _can_ stop new phrase segments from going down, and _can_
	    ;; stop new phrases from being started.

	    ;; Set head pointer to indicate we've inserted one item.
	    MVI     IV.QH,  R0  ; Re-read, as an interrupt may have occurred
	    ANDI    #$F0,   R0
	    INCR    R0
	    MVO     R0,     IV.QH

	    ;; Reset tail pointer, keeping "need ALD" bit and other flags.
	    MVI     IV.QT,  R0
	    ANDI    #$F0,   R0
	    MVO     R0,     IV.QT

	    ;; Reset the phrase pointer, to stop a long phrase.
	    CLRR    R0
	    MVO     R0,     IV.PPTR

	    ;; Queue a PA1 in the queue.  Since we're can't guarantee the user
	    ;; has included resrom.asm, let's just use the raw number (5).
	    MVII    #5,     R0
	    MVO     R0,     IV.Q

	    ;; Re-enable interrupts and wait for Intellivoice to shut up.
	    ;;
	    ;; We can't just jump to IV_WAIT.q_loop, as we need to reload
	    ;; IV.QH into R0, and I'm really committed to only using R0.
;	   JE      IV_WAIT
	    EIS
	    ; fallthrough into IV_WAIT
	    ENDP

;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_WAIT     Wait for voice queue to empty.			  ;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      15-Sep-2002 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_WAIT						      ;;
;;      R5      Return address					      ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;      R0      trashed.						    ;;
;;									  ;;
;;  NOTES								   ;;
;;      This waits until the Intellivoice is nearly completely quiescent.   ;;
;;      Some voice data may still be spoken from the last triggered	 ;;
;;      phrase.  To truly wait for *that* to be spoken, speak a 'pause'     ;;
;;      (eg. RESROM.pa1) and then call IV_WAIT.			     ;;
;; ------------------------------------------------------------------------ ;;
;;		   Copyright (c) 2002, Joseph Zbiciak		     ;;
;; ======================================================================== ;;
IV_WAIT     PROC
	    MVI     IV.QH,  R0
	    CMPI    #$80, R0	    ; test bit 7, leave if set.
	    BC      @@leave

	    ; Wait for queue to drain.
@@q_loop:   CMP     IV.QT,  R0
	    BNEQ    @@q_loop

	    ; Wait for FIFO and LRQ to say ready.
@@s_loop:   MVI     $81,    R0	  ; Read FIFO status.  0 == ready.
	    COMR    R0
	    AND     $80,    R0	  ; Merge w/ ALD status.  1 == ready
	    TSTR    R0
	    BPL     @@s_loop	    ; if bit 15 == 0, not ready.
	    
@@leave:    JR      R5
	    ENDP

;; ======================================================================== ;;
;;  End of File:  ivoice.asm						;;
;; ======================================================================== ;;

;* ======================================================================== *;
;*  These routines are placed into the public domain by their author.  All  *;
;*  copyright rights are hereby relinquished on the routines and data in    *;
;*  this file.  -- Joseph Zbiciak, 2008				     *;
;* ======================================================================== *;

;; ======================================================================== ;;
;;  NAME								    ;;
;;      IV_SAYNUM16 Say a 16-bit unsigned number using RESROM digits	;;
;;									  ;;
;;  AUTHOR								  ;;
;;      Joseph Zbiciak <intvnut AT gmail.com>			       ;;
;;									  ;;
;;  REVISION HISTORY							;;
;;      16-Sep-2002 Initial revision . . . . . . . . . . .  J. Zbiciak      ;;
;;									  ;;
;;  INPUTS for IV_SAYNUM16						  ;;
;;      R0      Number to "speak"					   ;;
;;      R5      Return address					      ;;
;;									  ;;
;;  OUTPUTS								 ;;
;;									  ;;
;;  DESCRIPTION							     ;;
;;      "Says" a 16-bit number using IV_PLAYW to queue up the phrase.       ;;
;;      Because the number may be built from several segments, it could     ;;
;;      easily eat up the queue.  I believe the longest number will take    ;;
;;      7 queue entries -- that is, fill the queue.  Thus, this code	;;
;;      could block, waiting for slots in the queue.			;;
;; ======================================================================== ;;

IV_SAYNUM16 PROC
	    PSHR    R5

	    TSTR    R0
	    BEQ     @@zero	  ; Special case:  Just say "zero"

	    ;; ------------------------------------------------------------ ;;
	    ;;  First, try to pull off 'thousands'.  We call ourselves      ;;
	    ;;  recursively to play the the number of thousands.	    ;;
	    ;; ------------------------------------------------------------ ;;
	    CLRR    R1
@@thloop:   INCR    R1
	    SUBI    #1000,  R0
	    BC      @@thloop

	    ADDI    #1000,  R0
	    PSHR    R0
	    DECR    R1
	    BEQ     @@no_thousand

	    CALL    IV_SAYNUM16.recurse

	    CALL    IV_PLAYW
	    DECLE   36  ; THOUSAND
	    
@@no_thousand
	    PULR    R1

	    ;; ------------------------------------------------------------ ;;
	    ;;  Now try to play hundreds.				   ;;
	    ;; ------------------------------------------------------------ ;;
	    MVII    #7-1, R0    ; ZERO
	    CMPI    #100,   R1
	    BNC     @@no_hundred

@@hloop:    INCR    R0
	    SUBI    #100,   R1
	    BC      @@hloop
	    ADDI    #100,   R1

	    PSHR    R1

	    CALL    IV_PLAYW.1

	    CALL    IV_PLAYW
	    DECLE   35  ; HUNDRED

	    PULR    R1
	    B       @@notrecurse    ; skip "PSHR R5"
@@recurse:  PSHR    R5	      ; recursive entry point for 'thousand'

@@no_hundred:
@@notrecurse:
	    MOVR    R1,     R0
	    BEQ     @@leave

	    SUBI    #20,    R1
	    BNC     @@teens

	    MVII    #27-1, R0   ; TWENTY
@@tyloop    INCR    R0
	    SUBI    #10,    R1
	    BC      @@tyloop
	    ADDI    #10,    R1

	    PSHR    R1
	    CALL    IV_PLAYW.1

	    PULR    R0
	    TSTR    R0
	    BEQ     @@leave

@@teens:
@@zero:     ADDI    #7, R0  ; ZERO

	    CALL    IV_PLAYW.1

@@leave     PULR    PC
	    ENDP

;; ======================================================================== ;;
;;  End of File:  saynum16.asm					      ;;
;; ======================================================================== ;;

IV_INIT_and_wait:     EQU IV_INIT

    ELSE

IV_INIT_and_wait:     EQU _wait	; No voice init; just WAIT.

    ENDI

	IF intybasic_flash

;; ======================================================================== ;;
;;  JLP "Save Game" support						 ;;
;; ======================================================================== ;;
JF.first    EQU     $8023
JF.last     EQU     $8024
JF.addr     EQU     $8025
JF.row      EQU     $8026
		   
JF.wrcmd    EQU     $802D
JF.rdcmd    EQU     $802E
JF.ercmd    EQU     $802F
JF.wrkey    EQU     $C0DE
JF.rdkey    EQU     $DEC0
JF.erkey    EQU     $BEEF

JF.write:   DECLE   JF.wrcmd,   JF.wrkey    ; Copy JLP RAM to flash row  
JF.read:    DECLE   JF.rdcmd,   JF.rdkey    ; Copy flash row to JLP RAM  
JF.erase:   DECLE   JF.ercmd,   JF.erkey    ; Erase flash sector 

;; ======================================================================== ;;
;;  JF.INIT	 Copy JLP save-game support routine to System RAM	;;
;; ======================================================================== ;;
JF.INIT     PROC
	    PSHR    R5	    
	    MVII    #@@__code,  R5
	    MVII    #JF.SYSRAM, R4
	    REPEAT  5       
	    MVI@    R5,	 R0      ; \_ Copy code fragment to System RAM
	    MVO@    R0,	 R4      ; /
	    ENDR
	    PULR    PC

	    ;; === start of code that will run from RAM
@@__code:   MVO@    R0,	 R1      ; JF.SYSRAM + 0: initiate command
	    ADD@    R1,	 PC      ; JF.SYSRAM + 1: Wait for JLP to return
	    JR      R5		  ; JF.SYSRAM + 2:
	    MVO@    R2,	 R2      ; JF.SYSRAM + 3: \__ simple ISR
	    JR      R5		  ; JF.SYSRAM + 4: /
	    ;; === end of code that will run from RAM
	    ENDP

;; ======================================================================== ;;
;;  JF.CMD	  Issue a JLP Flash command			       ;;
;;									  ;;
;;  INPUT								   ;;
;;      R0  Slot number to operate on				       ;;
;;      R1  Address to copy to/from in JLP RAM			      ;;
;;      @R5 Command to invoke:					      ;;
;;									  ;;
;;	      JF.write -- Copy JLP RAM to Flash			   ;;
;;	      JF.read  -- Copy Flash to JLP RAM			   ;;
;;	      JF.erase -- Erase flash sector			      ;;
;;									  ;;
;;  OUTPUT								  ;;
;;      R0 - R4 not modified.  (Saved and restored across call)	     ;;
;;      JLP command executed						;;
;;									  ;;
;;  NOTES								   ;;
;;      This code requires two short routines in the console's System RAM.  ;;
;;      It also requires that the system stack reside in System RAM.	;;
;;      Because an interrupt may occur during the code's execution, there   ;;
;;      must be sufficient stack space to service the interrupt (8 words).  ;;
;;									  ;;
;;      The code also relies on the fact that the EXEC ISR dispatch does    ;;
;;      not modify R2.  This allows us to initialize R2 for the ISR ahead   ;;
;;      of time, rather than in the ISR.				    ;;
;; ======================================================================== ;;
JF.CMD      PROC

	    MVO     R4,	 JF.SV.R4    ; \
	    MVII    #JF.SV.R0,  R4	  ;  |
	    MVO@    R0,	 R4	  ;  |- Save registers, but not on
	    MVO@    R1,	 R4	  ;  |  the stack.  (limit stack use)
	    MVO@    R2,	 R4	  ; /

	    MVI@    R5,	 R4	  ; Get command to invoke

	    MVO     R5,	 JF.SV.R5    ; save return address

	    DIS
	    MVO     R1,	 JF.addr     ; \_ Save SG arguments in JLP
	    MVO     R0,	 JF.row      ; /
					  
	    MVI@    R4,	 R1	  ; Get command address
	    MVI@    R4,	 R0	  ; Get unlock word
					  
	    MVII    #$100,      R4	  ; \
	    SDBD			    ;  |_ Save old ISR in save area
	    MVI@    R4,	 R2	  ;  |
	    MVO     R2,	 JF.SV.ISR   ; /
					  
	    MVII    #JF.SYSRAM + 3, R2      ; \
	    MVO     R2,	 $100	;  |_ Set up new ISR in RAM
	    SWAP    R2		      ;  |
	    MVO     R2,	 $101	; / 
					  
	    MVII    #$20,       R2	  ; Address of STIC handshake
	    JSRE    R5,  JF.SYSRAM	  ; Invoke the command
					  
	    MVI     JF.SV.ISR,  R2	  ; \
	    MVO     R2,	 $100	;  |_ Restore old ISR 
	    SWAP    R2		      ;  |
	    MVO     R2,	 $101	; /
					  
	    MVII    #JF.SV.R0,  R5	  ; \
	    MVI@    R5,	 R0	  ;  |
	    MVI@    R5,	 R1	  ;  |- Restore registers
	    MVI@    R5,	 R2	  ;  |
	    MVI@    R5,	 R4	  ; /
	    MVI@    R5,	 PC	  ; Return

	    ENDP


	ENDI

	IF intybasic_fastmult

; Quarter Square Multiplication
; Assembly code by Joe Zbiciak, 2015
; Released to public domain.

QSQR8_TBL:  PROC
	    DECLE   $3F80, $3F01, $3E82, $3E04, $3D86, $3D09, $3C8C, $3C10
	    DECLE   $3B94, $3B19, $3A9E, $3A24, $39AA, $3931, $38B8, $3840
	    DECLE   $37C8, $3751, $36DA, $3664, $35EE, $3579, $3504, $3490
	    DECLE   $341C, $33A9, $3336, $32C4, $3252, $31E1, $3170, $3100
	    DECLE   $3090, $3021, $2FB2, $2F44, $2ED6, $2E69, $2DFC, $2D90
	    DECLE   $2D24, $2CB9, $2C4E, $2BE4, $2B7A, $2B11, $2AA8, $2A40
	    DECLE   $29D8, $2971, $290A, $28A4, $283E, $27D9, $2774, $2710
	    DECLE   $26AC, $2649, $25E6, $2584, $2522, $24C1, $2460, $2400
	    DECLE   $23A0, $2341, $22E2, $2284, $2226, $21C9, $216C, $2110
	    DECLE   $20B4, $2059, $1FFE, $1FA4, $1F4A, $1EF1, $1E98, $1E40
	    DECLE   $1DE8, $1D91, $1D3A, $1CE4, $1C8E, $1C39, $1BE4, $1B90
	    DECLE   $1B3C, $1AE9, $1A96, $1A44, $19F2, $19A1, $1950, $1900
	    DECLE   $18B0, $1861, $1812, $17C4, $1776, $1729, $16DC, $1690
	    DECLE   $1644, $15F9, $15AE, $1564, $151A, $14D1, $1488, $1440
	    DECLE   $13F8, $13B1, $136A, $1324, $12DE, $1299, $1254, $1210
	    DECLE   $11CC, $1189, $1146, $1104, $10C2, $1081, $1040, $1000
	    DECLE   $0FC0, $0F81, $0F42, $0F04, $0EC6, $0E89, $0E4C, $0E10
	    DECLE   $0DD4, $0D99, $0D5E, $0D24, $0CEA, $0CB1, $0C78, $0C40
	    DECLE   $0C08, $0BD1, $0B9A, $0B64, $0B2E, $0AF9, $0AC4, $0A90
	    DECLE   $0A5C, $0A29, $09F6, $09C4, $0992, $0961, $0930, $0900
	    DECLE   $08D0, $08A1, $0872, $0844, $0816, $07E9, $07BC, $0790
	    DECLE   $0764, $0739, $070E, $06E4, $06BA, $0691, $0668, $0640
	    DECLE   $0618, $05F1, $05CA, $05A4, $057E, $0559, $0534, $0510
	    DECLE   $04EC, $04C9, $04A6, $0484, $0462, $0441, $0420, $0400
	    DECLE   $03E0, $03C1, $03A2, $0384, $0366, $0349, $032C, $0310
	    DECLE   $02F4, $02D9, $02BE, $02A4, $028A, $0271, $0258, $0240
	    DECLE   $0228, $0211, $01FA, $01E4, $01CE, $01B9, $01A4, $0190
	    DECLE   $017C, $0169, $0156, $0144, $0132, $0121, $0110, $0100
	    DECLE   $00F0, $00E1, $00D2, $00C4, $00B6, $00A9, $009C, $0090
	    DECLE   $0084, $0079, $006E, $0064, $005A, $0051, $0048, $0040
	    DECLE   $0038, $0031, $002A, $0024, $001E, $0019, $0014, $0010
	    DECLE   $000C, $0009, $0006, $0004, $0002, $0001, $0000
@@mid:
	    DECLE   $0000, $0000, $0001, $0002, $0004, $0006, $0009, $000C
	    DECLE   $0010, $0014, $0019, $001E, $0024, $002A, $0031, $0038
	    DECLE   $0040, $0048, $0051, $005A, $0064, $006E, $0079, $0084
	    DECLE   $0090, $009C, $00A9, $00B6, $00C4, $00D2, $00E1, $00F0
	    DECLE   $0100, $0110, $0121, $0132, $0144, $0156, $0169, $017C
	    DECLE   $0190, $01A4, $01B9, $01CE, $01E4, $01FA, $0211, $0228
	    DECLE   $0240, $0258, $0271, $028A, $02A4, $02BE, $02D9, $02F4
	    DECLE   $0310, $032C, $0349, $0366, $0384, $03A2, $03C1, $03E0
	    DECLE   $0400, $0420, $0441, $0462, $0484, $04A6, $04C9, $04EC
	    DECLE   $0510, $0534, $0559, $057E, $05A4, $05CA, $05F1, $0618
	    DECLE   $0640, $0668, $0691, $06BA, $06E4, $070E, $0739, $0764
	    DECLE   $0790, $07BC, $07E9, $0816, $0844, $0872, $08A1, $08D0
	    DECLE   $0900, $0930, $0961, $0992, $09C4, $09F6, $0A29, $0A5C
	    DECLE   $0A90, $0AC4, $0AF9, $0B2E, $0B64, $0B9A, $0BD1, $0C08
	    DECLE   $0C40, $0C78, $0CB1, $0CEA, $0D24, $0D5E, $0D99, $0DD4
	    DECLE   $0E10, $0E4C, $0E89, $0EC6, $0F04, $0F42, $0F81, $0FC0
	    DECLE   $1000, $1040, $1081, $10C2, $1104, $1146, $1189, $11CC
	    DECLE   $1210, $1254, $1299, $12DE, $1324, $136A, $13B1, $13F8
	    DECLE   $1440, $1488, $14D1, $151A, $1564, $15AE, $15F9, $1644
	    DECLE   $1690, $16DC, $1729, $1776, $17C4, $1812, $1861, $18B0
	    DECLE   $1900, $1950, $19A1, $19F2, $1A44, $1A96, $1AE9, $1B3C
	    DECLE   $1B90, $1BE4, $1C39, $1C8E, $1CE4, $1D3A, $1D91, $1DE8
	    DECLE   $1E40, $1E98, $1EF1, $1F4A, $1FA4, $1FFE, $2059, $20B4
	    DECLE   $2110, $216C, $21C9, $2226, $2284, $22E2, $2341, $23A0
	    DECLE   $2400, $2460, $24C1, $2522, $2584, $25E6, $2649, $26AC
	    DECLE   $2710, $2774, $27D9, $283E, $28A4, $290A, $2971, $29D8
	    DECLE   $2A40, $2AA8, $2B11, $2B7A, $2BE4, $2C4E, $2CB9, $2D24
	    DECLE   $2D90, $2DFC, $2E69, $2ED6, $2F44, $2FB2, $3021, $3090
	    DECLE   $3100, $3170, $31E1, $3252, $32C4, $3336, $33A9, $341C
	    DECLE   $3490, $3504, $3579, $35EE, $3664, $36DA, $3751, $37C8
	    DECLE   $3840, $38B8, $3931, $39AA, $3A24, $3A9E, $3B19, $3B94
	    DECLE   $3C10, $3C8C, $3D09, $3D86, $3E04, $3E82, $3F01, $3F80
	    DECLE   $4000, $4080, $4101, $4182, $4204, $4286, $4309, $438C
	    DECLE   $4410, $4494, $4519, $459E, $4624, $46AA, $4731, $47B8
	    DECLE   $4840, $48C8, $4951, $49DA, $4A64, $4AEE, $4B79, $4C04
	    DECLE   $4C90, $4D1C, $4DA9, $4E36, $4EC4, $4F52, $4FE1, $5070
	    DECLE   $5100, $5190, $5221, $52B2, $5344, $53D6, $5469, $54FC
	    DECLE   $5590, $5624, $56B9, $574E, $57E4, $587A, $5911, $59A8
	    DECLE   $5A40, $5AD8, $5B71, $5C0A, $5CA4, $5D3E, $5DD9, $5E74
	    DECLE   $5F10, $5FAC, $6049, $60E6, $6184, $6222, $62C1, $6360
	    DECLE   $6400, $64A0, $6541, $65E2, $6684, $6726, $67C9, $686C
	    DECLE   $6910, $69B4, $6A59, $6AFE, $6BA4, $6C4A, $6CF1, $6D98
	    DECLE   $6E40, $6EE8, $6F91, $703A, $70E4, $718E, $7239, $72E4
	    DECLE   $7390, $743C, $74E9, $7596, $7644, $76F2, $77A1, $7850
	    DECLE   $7900, $79B0, $7A61, $7B12, $7BC4, $7C76, $7D29, $7DDC
	    DECLE   $7E90, $7F44, $7FF9, $80AE, $8164, $821A, $82D1, $8388
	    DECLE   $8440, $84F8, $85B1, $866A, $8724, $87DE, $8899, $8954
	    DECLE   $8A10, $8ACC, $8B89, $8C46, $8D04, $8DC2, $8E81, $8F40
	    DECLE   $9000, $90C0, $9181, $9242, $9304, $93C6, $9489, $954C
	    DECLE   $9610, $96D4, $9799, $985E, $9924, $99EA, $9AB1, $9B78
	    DECLE   $9C40, $9D08, $9DD1, $9E9A, $9F64, $A02E, $A0F9, $A1C4
	    DECLE   $A290, $A35C, $A429, $A4F6, $A5C4, $A692, $A761, $A830
	    DECLE   $A900, $A9D0, $AAA1, $AB72, $AC44, $AD16, $ADE9, $AEBC
	    DECLE   $AF90, $B064, $B139, $B20E, $B2E4, $B3BA, $B491, $B568
	    DECLE   $B640, $B718, $B7F1, $B8CA, $B9A4, $BA7E, $BB59, $BC34
	    DECLE   $BD10, $BDEC, $BEC9, $BFA6, $C084, $C162, $C241, $C320
	    DECLE   $C400, $C4E0, $C5C1, $C6A2, $C784, $C866, $C949, $CA2C
	    DECLE   $CB10, $CBF4, $CCD9, $CDBE, $CEA4, $CF8A, $D071, $D158
	    DECLE   $D240, $D328, $D411, $D4FA, $D5E4, $D6CE, $D7B9, $D8A4
	    DECLE   $D990, $DA7C, $DB69, $DC56, $DD44, $DE32, $DF21, $E010
	    DECLE   $E100, $E1F0, $E2E1, $E3D2, $E4C4, $E5B6, $E6A9, $E79C
	    DECLE   $E890, $E984, $EA79, $EB6E, $EC64, $ED5A, $EE51, $EF48
	    DECLE   $F040, $F138, $F231, $F32A, $F424, $F51E, $F619, $F714
	    DECLE   $F810, $F90C, $FA09, $FB06, $FC04, $FD02, $FE01
	    ENDP

; R0 = R0 * R1, where R0 and R1 are unsigned 8-bit values
; Destroys R1, R4
qs_mpy8:    PROC
	    MOVR    R0,	     R4      ;   6
	    ADDI    #QSQR8_TBL.mid, R1      ;   8
	    ADDR    R1,	     R4      ;   6   a + b
	    SUBR    R0,	     R1      ;   6   a - b
@@ok:       MVI@    R4,	     R0      ;   8
	    SUB@    R1,	     R0      ;   8
	    JR      R5		      ;   7
					    ;----
					    ;  49
	    ENDP
	    

; R1 = R0 * R1, where R0 and R1 are 16-bit values
; destroys R0, R2, R3, R4, R5
qs_mpy16:   PROC
	    PSHR    R5		  ;   9
				   
	    ; Unpack lo/hi
	    MOVR    R0,	 R2      ;   6   
	    ANDI    #$FF,       R0      ;   8   R0 is lo(a)
	    XORR    R0,	 R2      ;   6   
	    SWAP    R2		  ;   6   R2 is hi(a)

	    MOVR    R1,	 R3      ;   6   R3 is orig 16-bit b
	    ANDI    #$FF,       R1      ;   8   R1 is lo(b)
	    MOVR    R1,	 R5      ;   6   R5 is lo(b)
	    XORR    R1,	 R3      ;   6   
	    SWAP    R3		  ;   6   R3 is hi(b)
					;----
					;  67
					
	    ; lo * lo		   
	    MOVR    R0,	 R4      ;   6   R4 is lo(a)
	    ADDI    #QSQR8_TBL.mid, R1  ;   8
	    ADDR    R1,	 R4      ;   6   R4 = lo(a) + lo(b)
	    SUBR    R0,	 R1      ;   6   R1 = lo(a) - lo(b)
					
@@pos_ll:   MVI@    R4,	 R4      ;   8   R4 = qstbl[lo(a)+lo(b)]
	    SUB@    R1,	 R4      ;   8   R4 = lo(a)*lo(b)
					;----
					;  42
					;  67 (carried forward)
					;----
					; 109
				       
	    ; lo * hi		  
	    MOVR    R0,	 R1      ;   6   R0 = R1 = lo(a)
	    ADDI    #QSQR8_TBL.mid, R3  ;   8
	    ADDR    R3,	 R1      ;   6   R1 = hi(b) + lo(a)
	    SUBR    R0,	 R3      ;   6   R3 = hi(b) - lo(a)
				       
@@pos_lh:   MVI@    R1,	 R1      ;   8   R1 = qstbl[hi(b)-lo(a)]
	    SUB@    R3,	 R1      ;   8   R1 = lo(a)*hi(b)
					;----
					;  42
					; 109 (carried forward)
					;----
					; 151
				       
	    ; hi * lo		  
	    MOVR    R5,	 R0      ;   6   R5 = R0 = lo(b)
	    ADDI    #QSQR8_TBL.mid, R2  ;   8
	    ADDR    R2,	 R5      ;   6   R3 = hi(a) + lo(b)
	    SUBR    R0,	 R2      ;   6   R2 = hi(a) - lo(b)
				       
@@pos_hl:   ADD@    R5,	 R1      ;   8   \_ R1 = lo(a)*hi(b)+hi(a)*lo(b)
	    SUB@    R2,	 R1      ;   8   /
					;----
					;  42
					; 151 (carried forward)
					;----
					; 193
				       
	    SWAP    R1		  ;   6   \_ shift upper product left 8
	    ANDI    #$FF00,     R1      ;   8   /
	    ADDR    R4,	 R1      ;   6   final product
	    PULR    PC		  ;  12
					;----
					;  32
					; 193 (carried forward)
					;----
					; 225
	    ENDP

	ENDI

	IF intybasic_fastdiv

; Fast unsigned division/remainder
; Assembly code by Oscar Toledo G. Jul/10/2015
; Released to public domain.

	; Ultrafast unsigned division/remainder operation
	; Entry: R0 = Dividend
	;	R1 = Divisor
	; Output: R0 = Quotient
	;	 R2 = Remainder
	; Worst case: 6 + 6 + 9 + 496 = 517 cycles
	; Best case: 6 + (6 + 7) * 16 = 214 cycles

uf_udiv16:	PROC
	CLRR R2		; 6
	SLLC R0,1	; 6
	BC @@1		; 7/9
	SLLC R0,1	; 6
	BC @@2		; 7/9
	SLLC R0,1	; 6
	BC @@3		; 7/9
	SLLC R0,1	; 6
	BC @@4		; 7/9
	SLLC R0,1	; 6
	BC @@5		; 7/9
	SLLC R0,1	; 6
	BC @@6		; 7/9
	SLLC R0,1	; 6
	BC @@7		; 7/9
	SLLC R0,1	; 6
	BC @@8		; 7/9
	SLLC R0,1	; 6
	BC @@9		; 7/9
	SLLC R0,1	; 6
	BC @@10		; 7/9
	SLLC R0,1	; 6
	BC @@11		; 7/9
	SLLC R0,1	; 6
	BC @@12		; 7/9
	SLLC R0,1	; 6
	BC @@13		; 7/9
	SLLC R0,1	; 6
	BC @@14		; 7/9
	SLLC R0,1	; 6
	BC @@15		; 7/9
	SLLC R0,1	; 6
	BC @@16		; 7/9
	JR R5

@@1:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@2:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@3:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@4:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@5:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@6:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@7:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@8:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@9:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@10:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@11:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@12:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@13:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@14:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@15:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
@@16:	RLC R2,1	; 6
	CMPR R1,R2	; 6
	BNC $+3		; 7/9
	SUBR R1,R2	; 6
	RLC R0,1	; 6
	JR R5
	
	ENDP

	ENDI

	ROM.End

	ROM.OutputRomStats

	ORG $200,$200,"-RWB"

Q2:	; Reserved label for #BACKTAB

	;
	; 16-bits variables
	; Note IntyBASIC variables grow up starting in $308.
	;

BASE_16BIT_SYSTEM_VARS: QSET $33f
    IF intybasic_voice
BASE_16BIT_SYSTEM_VARS: QSET BASE_16BIT_SYSTEM_VARS-10
    ENDI
    IF intybasic_col
BASE_16BIT_SYSTEM_VARS: QSET BASE_16BIT_SYSTEM_VARS-8
    ENDI
    IF intybasic_scroll
BASE_16BIT_SYSTEM_VARS: QSET BASE_16BIT_SYSTEM_VARS-20
    ENDI

	ORG BASE_16BIT_SYSTEM_VARS,BASE_16BIT_SYSTEM_VARS,"-RWB"

    IF intybasic_voice
IV.Q:      RMB 8    ; IV_xxx	16-bit	  Voice queue  (8 words)
IV.FPTR:   RMB 1    ; IV_xxx	16-bit	  Current FIFO ptr.
IV.PPTR:   RMB 1    ; IV_xxx	16-bit	  Current Phrase ptr.
    ENDI
    IF intybasic_col
_col0:      RMB 1       ; Collision status for MOB0
_col1:      RMB 1       ; Collision status for MOB1
_col2:      RMB 1       ; Collision status for MOB2
_col3:      RMB 1       ; Collision status for MOB3
_col4:      RMB 1       ; Collision status for MOB4
_col5:      RMB 1       ; Collision status for MOB5
_col6:      RMB 1       ; Collision status for MOB6
_col7:      RMB 1       ; Collision status for MOB7
    ENDI
    IF intybasic_scroll
_scroll_buffer: RMB 20  ; Sometimes this is unused
    ENDI
_music_gosub:	RMB 1	; GOSUB pointer
_music_table:	RMB 1	; Note table
_music_p:	RMB 1	; Pointer to music
_frame:		RMB 1   ; Current frame
_read:		RMB 1   ; Pointer to DATA
_gram_bitmap:   RMB 1   ; Bitmap for definition
_gram2_bitmap:  RMB 1   ; Secondary bitmap for definition
_screen:	RMB 1	; Pointer to current screen position
_color:		RMB 1	; Current color

Q1:			; Reserved label for #MOBSHADOW
_mobs:      RMB 3*8     ; MOB buffer

SCRATCH:    ORG $100,$100,"-RWBN"
	;
	; 8-bits variables
	;
ISRVEC:     RMB 2       ; Pointer to ISR vector (required by Intellivision ROM)
_int:       RMB 1       ; Signals interrupt received
_ntsc:      RMB 1       ; bit 0 = 1=NTSC, 0=PAL. Bit 1 = 1=ECS detected.
_rand:      RMB 1       ; Pseudo-random value
_gram_target:   RMB 1   ; Contains GRAM card number
_gram_total:    RMB 1   ; Contains total GRAM cards for definition
_gram2_target:  RMB 1   ; Contains GRAM card number
_gram2_total:   RMB 1   ; Contains total GRAM cards for definition
_mode_select:   RMB 1   ; Graphics mode selection
_border_color:  RMB 1   ; Border color
_border_mask:   RMB 1   ; Border mask
    IF intybasic_keypad
_cnt1_p0:   RMB 1       ; Debouncing 1
_cnt1_p1:   RMB 1       ; Debouncing 2
_cnt1_key:  RMB 1       ; Currently pressed key
_cnt2_p0:   RMB 1       ; Debouncing 1
_cnt2_p1:   RMB 1       ; Debouncing 2
_cnt2_key:  RMB 1       ; Currently pressed key
    ENDI
    IF intybasic_scroll
_scroll_x:  RMB 1       ; Scroll X offset
_scroll_y:  RMB 1       ; Scroll Y offset
_scroll_d:  RMB 1       ; Scroll direction
    ENDI
    IF intybasic_music
_music_start:	RMB 2	; Start of music

_music_mode: RMB 1      ; Music mode (0= Not using PSG, 2= Simple, 4= Full, add 1 if using noise channel for drums)
_music_frame: RMB 1     ; Music frame (for 50 hz fixed)
_music_tc:  RMB 1       ; Time counter
_music_t:   RMB 1       ; Time base
_music_i1:  RMB 1       ; Instrument 1 
_music_s1:  RMB 1       ; Sample pointer 1
_music_n1:  RMB 1       ; Note 1
_music_i2:  RMB 1       ; Instrument 2
_music_s2:  RMB 1       ; Sample pointer 2
_music_n2:  RMB 1       ; Note 2
_music_i3:  RMB 1       ; Instrument 3
_music_s3:  RMB 1       ; Sample pointer 3
_music_n3:  RMB 1       ; Note 3
_music_s4:  RMB 1       ; Sample pointer 4
_music_n4:  RMB 1       ; Note 4 (really it's drum)

_music_freq10:	RMB 1   ; Low byte frequency A
_music_freq20:	RMB 1   ; Low byte frequency B
_music_freq30:	RMB 1   ; Low byte frequency C
_music_freq11:	RMB 1   ; High byte frequency A
_music_freq21:	RMB 1   ; High byte frequency B
_music_freq31:	RMB 1   ; High byte frequency C
_music_mix:	RMB 1   ; Mixer
_music_noise:	RMB 1   ; Noise
_music_vol1:	RMB 1   ; Volume A
_music_vol2:	RMB 1   ; Volume B
_music_vol3:	RMB 1   ; Volume C
    ENDI
    IF intybasic_music_ecs
_music_i5:  RMB 1       ; Instrument 5
_music_s5:  RMB 1       ; Sample pointer 5
_music_n5:  RMB 1       ; Note 5
_music_i6:  RMB 1       ; Instrument 6
_music_s6:  RMB 1       ; Sample pointer 6
_music_n6:  RMB 1       ; Note 6
_music_i7:  RMB 1       ; Instrument 7
_music_s7:  RMB 1       ; Sample pointer 7
_music_n7:  RMB 1       ; Note 7
_music_s8:  RMB 1       ; Sample pointer 8
_music_n8:  RMB 1       ; Note 8 (really it's drum)

_music2_freq10:	RMB 1   ; Low byte frequency A
_music2_freq20:	RMB 1   ; Low byte frequency B
_music2_freq30:	RMB 1   ; Low byte frequency C
_music2_freq11:	RMB 1   ; High byte frequency A
_music2_freq21:	RMB 1   ; High byte frequency B
_music2_freq31:	RMB 1   ; High byte frequency C
_music2_mix:	RMB 1   ; Mixer
_music2_noise:	RMB 1   ; Noise
_music2_vol1:	RMB 1   ; Volume A
_music2_vol2:	RMB 1   ; Volume B
_music2_vol3:	RMB 1   ; Volume C
    ENDI
    IF intybasic_music_volume
_music_vol:	RMB 1	; Global music volume
    ENDI
    IF intybasic_voice
IV.QH:     RMB 1    ; IV_xxx	8-bit	   Voice queue head
IV.QT:     RMB 1    ; IV_xxx	8-bit	   Voice queue tail
IV.FLEN:   RMB 1    ; IV_xxx	8-bit	   Length of FIFO data
    ENDI

var_ACTION:	RMB 1	; ACTION
var_DEBOUNCE:	RMB 1	; DEBOUNCE
var_I:	RMB 1	; I
var_INPUT:	RMB 1	; INPUT
var_J:	RMB 1	; J
var_K:	RMB 1	; K
var_MAX_ENTRY:	RMB 1	; MAX_ENTRY
var_SELECTED_ENTRY:	RMB 1	; SELECTED_ENTRY
var_SELENT_LENGTH:	RMB 1	; SELENT_LENGTH
var_SELENT_START:	RMB 1	; SELENT_START
var_VOLUME:	RMB 1	; VOLUME
var_WAVEFRAME:	RMB 1	; WAVEFRAME
_SCRATCH:	EQU $

SYSTEM:	ORG $2F0, $2F0, "-RWBN"
STACK:	RMB 24
var_&DISP_COLOR:	RMB 1	; #DISP_COLOR
var_&F_FROM:	RMB 1	; #F_FROM
var_&F_TO:	RMB 1	; #F_TO
var_&F_TOTAL:	RMB 1	; #F_TOTAL
var_&SNDADD:	RMB 1	; #SNDADD
var_&SNDCMD:	RMB 1	; #SNDCMD
var_&TMP:	RMB 1	; #TMP
_SYSTEM:	EQU $
