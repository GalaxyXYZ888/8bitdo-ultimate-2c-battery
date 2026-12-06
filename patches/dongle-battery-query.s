/* Dongle v1.03: answer the vendor request  81 05 B0 00  with the paired pad's battery level.
 *
 * Tried on one unit (Ultimate 2C Wireless, Wukong Edition: pad 1.09, dongle 1.03): 100 % over 2.4 GHz, 30/30 replies identical
 * on an idle dongle (level 0 when no pad is linked), normal flash reads unaffected. See docs/03-dongle-patch.md.
 *
 * Hook: both calls of iap_dispatch in the USB interrupt handler (img 0x6480 and 0x64ba, in the RAM-code block) are redirected
 * here. r0 = pointer to the received 64-byte OUT report (byte 0 = 0x81, byte 1 = 0x05, bytes 2-3 = command). Anything that is
 * not 81 05 B0 00 falls straight through to the original iap_dispatch with r0 (and r1) untouched.
 *
 * Reply (64 bytes, the framing every handler of the updater protocol uses): 02 05 00 00 B0 00 ... and the level at byte 18.
 * Level source: the pad relays 0-100 in spare bits of the RF button word; the RF frame is the global at 0x8430f4 (the same
 * struct the XInput report builder reads as r4): level = (RF[5] >> 3) | (RF[6] & 0x60). The pad needs the controller patch
 * too (patches/pad-battery-ctrl.s) or those bits are 0 and the reply carries level 0.
 *
 * Placed (img addresses): tramp1 0x6480, tramp2 0x64ba, shim 0x8368 (in the zero pad 0x8350-0x8400; the first 24 bytes are left
 * free for upstream's XInput-relay shim, which this image does not include); 96 bytes, 56 left. Cross-block call targets are written as img address + 0x6000 (see tools/linux/build_patched_images.sh).
 */

.section .tramp1, "ax"
	tjl shim

.section .tramp2, "ax"
	tjl shim

.section .shim, "ax"
shim:
	tpush {r4, r5, lr}
	tmov r4, r0
	tloadrb r3, [r4, #0]
	tcmp r3, #0x81
	tjne orig
	tloadrb r3, [r4, #1]
	tcmp r3, #5
	tjne orig
	tloadrb r3, [r4, #2]
	tcmp r3, #0xb0
	tjne orig
	tloadrb r3, [r4, #3]
	tcmp r3, #0
	tjne orig

	tsub sp, #64
	tmov r5, sp
	tmov r0, sp
	tmovs r1, #0
	tmovs r2, #0x40
	tjl memset
	tmovs r3, #2
	tstorerb r3, [r5, #0]
	tmovs r3, #5
	tstorerb r3, [r5, #1]
	tmovs r3, #0xb0
	tstorerb r3, [r5, #4]
	tloadr r2, rf_ptr
	tloadrb r3, [r2, #5]
	tshftr r3, r3, #3
	tloadrb r2, [r2, #6]
	tmovs r1, #0x60
	tand r2, r1
	tor r3, r2
	tstorerb r3, [r5, #18]
	tmov r0, sp
	tmovs r1, #0x40
	tjl send_reply
	tadd sp, #64
	tpop {r4, r5, pc}

orig:
	tmov r0, r4
	tjl iap_dispatch
	tpop {r4, r5, pc}

	.balign 4
rf_ptr:	.word 0x8430f4
