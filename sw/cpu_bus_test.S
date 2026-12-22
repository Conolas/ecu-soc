.section .vectors, "ax"
.option push
.option norvc
.global _vectors
_vectors:
  j _trap_fail   # 0x00 slot 0: exception
  j _trap_fail   # 0x04 slot 1
  j _trap_fail   # 0x08 slot 2
  j _trap_fail   # 0x0C slot 3: msi
  j _trap_fail   # 0x10 slot 4
  j _trap_fail   # 0x14 slot 5
  j _trap_fail   # 0x18 slot 6
  j _isr_timer   # 0x1C slot 7: timer IRQ
  j _trap_fail   # 0x20 slot 8
  j _trap_fail   # 0x24 slot 9
  j _trap_fail   # 0x28 slot 10
  j _isr_fault   # 0x2C slot 11: external/fault IRQ
  .rept 20
  j _trap_fail   # 0x30..0x7C slots 12..31
  .endr
.option pop

.section .text.start, "ax"
.global _start
_start:
  li    sp, 0x20000FC0

  # Ensure vectored mtvec = _vectors | 1
  la    t0, _vectors
  ori   t0, t0, 1
  csrw  mtvec, t0

  # 1. Read all six peripheral ID registers
  li    t0, 0x10000000
  lw    t1, 0(t0)
  li    t2, 0x54494D01      # TMR
  bne   t1, t2, _fail

  li    t0, 0x10001000
  lw    t1, 0(t0)
  li    t2, 0x49324301      # I2C
  bne   t1, t2, _fail

  li    t0, 0x10002000
  lw    t1, 0(t0)
  li    t2, 0x53454E01      # SENS
  bne   t1, t2, _fail

  li    t0, 0x10003000
  lw    t1, 0(t0)
  li    t2, 0x50494401      # PID
  bne   t1, t2, _fail

  li    t0, 0x10004000
  lw    t1, 0(t0)
  li    t2, 0x50574D01      # PWM
  bne   t1, t2, _fail

  li    t0, 0x10005000
  lw    t1, 0(t0)
  li    t2, 0x53414601      # SAFE
  bne   t1, t2, _fail

  # 2. Peripheral bank write/readback (TMR stub scratch at +0x004)
  li    t0, 0x10000004
  li    t2, 0xDEADC0DE
  sw    t2, 0(t0)
  lw    t1, 0(t0)
  bne   t1, t2, _fail

  # 3. RAM word R/W + byte-lane store (sb, be=0001)
  li    t0, 0x20000000
  li    t2, 0xA55A1234
  sw    t2, 0(t0)
  lw    t1, 0(t0)
  bne   t1, t2, _fail

  li    t3, 0x78
  sb    t3, 0(t0)
  lw    t1, 0(t0)
  li    t2, 0xA55A1278
  bne   t1, t2, _fail

  # 4. Clear IRQ flag word and enable MTIE (bit 7) + MEIE (bit 11) + MIE (bit 3)
  li    t0, 0x20000004
  sw    zero, 0(t0)
  li    t0, 0x880
  csrw  mie, t0
  csrsi mstatus, 0x8

  # 5. Request stimulus-driven timer IRQ (mailbox=1), bounded wait
  li    t0, 0x20000FFC
  li    t1, 0x00000001
  sw    t1, 0(t0)
  li    t0, 0x20000004
  li    t2, 200
_wait_tmr_irq:
  lw    t1, 0(t0)
  andi  t1, t1, 1
  bnez  t1, _tmr_irq_ok
  addi  t2, t2, -1
  bnez  t2, _wait_tmr_irq
  j     _fail

_tmr_irq_ok:
  # 6. Request stimulus-driven fault IRQ (mailbox=2), bounded wait
  li    t0, 0x20000FFC
  li    t1, 0x00000002
  sw    t1, 0(t0)
  li    t0, 0x20000004
  li    t2, 200
_wait_flt_irq:
  lw    t1, 0(t0)
  andi  t1, t1, 2
  bnez  t1, _flt_irq_ok
  addi  t2, t2, -1
  bnez  t2, _wait_flt_irq
  j     _fail

_flt_irq_ok:
  # Confirm both IRQ flags are set (0x3)
  lw    t1, 0(t0)
  li    t2, 3
  bne   t1, t2, _fail

  # 7. Write fresh RAM signature, then mailbox PASS
  li    t0, 0x20000008
  li    t1, 0xC0DE2026
  sw    t1, 0(t0)

  li    t0, 0x20000FFC
  li    t1, 0x0000600D
  sw    t1, 0(t0)
  j     _done

_isr_timer:
  addi  sp, sp, -8
  sw    t0, 0(sp)
  sw    t1, 4(sp)
  li    t0, 0x20000004
  lw    t1, 0(t0)
  ori   t1, t1, 1
  sw    t1, 0(t0)
  lw    t0, 0(sp)
  lw    t1, 4(sp)
  addi  sp, sp, 8
  mret

_isr_fault:
  addi  sp, sp, -8
  sw    t0, 0(sp)
  sw    t1, 4(sp)
  li    t0, 0x20000004
  lw    t1, 0(t0)
  ori   t1, t1, 2
  sw    t1, 0(t0)
  lw    t0, 0(sp)
  lw    t1, 4(sp)
  addi  sp, sp, 8
  mret

_fail:
  li    t0, 0x20000FFC
  li    t1, 0x0000BAD0
  sw    t1, 0(t0)

_done:
  wfi
  j     _done

_trap_fail:
  j     _fail
