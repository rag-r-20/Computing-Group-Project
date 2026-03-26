  .syntax unified
  .cpu cortex-m4
  .fpu softvfp
  .thumb

  .global Main
  .global SysTick_Handler
  .global accel_x_raw
  .global accel_y_raw
  .global accel_z_raw
  .global accel_init_status

  .extern BSP_ACCELERO_Init
  .extern BSP_ACCELERO_GetXYZ
  .extern HAL_IncTick

  #include "definitions.S"

  .section .text
  .type Main, %function
Main:
  ADD   SP, SP, #8
  PUSH  {R4-R8,LR}

  @ Enable GPIOE and configure LED pins (8..15) as outputs.
  LDR   R4, =RCC_AHBENR
  LDR   R5, [R4]
  ORR   R5, R5, #(1 << RCC_AHBENR_GPIOEEN_BIT)
  STR   R5, [R4]

  LDR   R4, =GPIOE_MODER
  LDR   R5, [R4]
  LDR   R6, =0x0000FFFF
  AND   R5, R5, R6
  LDR   R6, =0x55550000
  ORR   R5, R5, R6
  STR   R5, [R4]

  LDR   R4, =GPIOE_ODR
  LDR   R5, [R4]
  LDR   R6, =0x0000FF00
  BIC   R5, R5, R6
  STR   R5, [R4]

  @ Reset timing flags/counters
  LDR   R4, =ms_counter
  MOVS  R5, #0
  STR   R5, [R4]

  LDR   R4, =sample_due
  STR   R5, [R4]

  @ Configure SysTick for 1ms interrupts at 8MHz core clock
  LDR   R4, =SCB_ICSR
  LDR   R5, =SCB_ICSR_PENDSTCLR
  STR   R5, [R4]

  LDR   R4, =SYSTICK_CSR
  MOVS  R5, #0
  STR   R5, [R4]

  LDR   R4, =SYSTICK_LOAD
  LDR   R5, =7999
  STR   R5, [R4]

  LDR   R4, =SYSTICK_VAL
  MOVS  R5, #1
  STR   R5, [R4]

  LDR   R4, =SYSTICK_CSR
  MOVS  R5, #7
  STR   R5, [R4]

  @ Initialize accelerometer through BSP/HAL stack
  BL    BSP_ACCELERO_Init
  LDR   R4, =accel_init_status
  STR   R0, [R4]

  @ Capture baseline tilt and initialize filtered state.
  LDR   R0, =accel_xyz_buffer
  BL    BSP_ACCELERO_GetXYZ

  LDR   R4, =accel_xyz_buffer
  LDRSH R5, [R4, #0]
  LDRSH R6, [R4, #2]

  LDR   R4, =x0
  STR   R5, [R4]
  LDR   R4, =y0
  STR   R6, [R4]

  LDR   R4, =x_filt
  STR   R5, [R4]
  LDR   R4, =y_filt
  STR   R6, [R4]

Main_Loop:
  LDR   R4, =sample_due
Wait_For_100ms:
  LDR   R5, [R4]
  CMP   R5, #0
  BEQ   Wait_For_100ms

  MOVS  R5, #0
  STR   R5, [R4]

  @ Read raw XYZ (mg) into 3x int16_t buffer
  LDR   R0, =accel_xyz_buffer
  BL    BSP_ACCELERO_GetXYZ

  LDR   R4, =accel_xyz_buffer
  LDRSH R5, [R4, #0]
  LDRSH R6, [R4, #2]
  LDRSH R7, [R4, #4]

  @ Publish latest raw samples for debugger/watch.
  LDR   R4, =accel_x_raw
  STR   R5, [R4]
  LDR   R4, =accel_y_raw
  STR   R6, [R4]
  LDR   R4, =accel_z_raw
  STR   R7, [R4]

  @ Smooth X/Y: filt += (sample - filt) / 4
  LDR   R4, =x_filt
  LDR   R0, [R4]
  SUB   R1, R5, R0
  ASR   R1, R1, #1
  ADD   R0, R0, R1
  STR   R0, [R4]

  LDR   R4, =y_filt
  LDR   R1, [R4]
  SUB   R2, R6, R1
  ASR   R2, R2, #1
  ADD   R1, R1, R2
  STR   R1, [R4]

  @ Baseline-relative tilt vector.
  LDR   R4, =x0
  LDR   R2, [R4]
  SUB   R2, R0, R2                @ dx

  LDR   R4, =y0
  LDR   R3, [R4]
  SUB   R3, R1, R3                @ dy
  RSB   R3, R3, #0                @ invert Y so physical up/down matches LED map

  @ abs(dx) -> R4, abs(dy) -> R5
  MOV   R4, R2
  CMP   R4, #0
  BGE   .Labsx_done
  RSB   R4, R4, #0
.Labsx_done:
  MOV   R5, R3
  CMP   R5, #0
  BGE   .Labsy_done
  RSB   R5, R5, #0
.Labsy_done:

  @ Deadzone: keep north near zero tilt.
  LDR   R6, =DEADZONE
  CMP   R4, R6
  BGT   .Lclassify
  CMP   R5, R6
  BGT   .Lclassify
  MOVS  R6, #0                    @ index = N
  B     .Lset_led

.Lclassify:
  CMP   R3, #0
  BLT   .Lsouth

  CMP   R2, #0
  BLT   .Lnw

  @ NE quadrant
  LSL   R7, R4, #1                @ 2*|dx|
  CMP   R5, R7
  BGE   .Lnorth
  LSL   R7, R5, #1                @ 2*|dy|
  CMP   R4, R7
  BGE   .Least
  MOVS  R6, #1                    @ NE
  B     .Lset_led

.Lnw:
  LSL   R7, R4, #1
  CMP   R5, R7
  BGE   .Lnorth
  LSL   R7, R5, #1
  CMP   R4, R7
  BGE   .Lwest
  MOVS  R6, #7                    @ NW
  B     .Lset_led

.Lsouth:
  CMP   R2, #0
  BLT   .Lsw

  @ SE quadrant
  LSL   R7, R4, #1
  CMP   R5, R7
  BGE   .Lsouth_idx
  LSL   R7, R5, #1
  CMP   R4, R7
  BGE   .Least
  MOVS  R6, #3                    @ SE
  B     .Lset_led

.Lsw:
  LSL   R7, R4, #1
  CMP   R5, R7
  BGE   .Lsouth_idx
  LSL   R7, R5, #1
  CMP   R4, R7
  BGE   .Lwest
  MOVS  R6, #5                    @ SW
  B     .Lset_led

.Lnorth:
  MOVS  R6, #0
  B     .Lset_led

.Least:
  MOVS  R6, #2
  B     .Lset_led

.Lsouth_idx:
  MOVS  R6, #4
  B     .Lset_led

.Lwest:
  MOVS  R6, #6

.Lset_led:
  LDR   R4, =led_masks
  LSL   R6, R6, #2
  LDR   R6, [R4, R6]

  LDR   R4, =GPIOE_ODR
  LDR   R0, [R4]
  LDR   R1, =0x0000FF00
  BIC   R0, R0, R1
  ORR   R0, R0, R6
  STR   R0, [R4]

  B     Main_Loop

  .type SysTick_Handler, %function
SysTick_Handler:
  PUSH  {R4,LR}

  BL    HAL_IncTick

  LDR   R4, =ms_counter
  LDR   R0, [R4]
  ADDS  R0, R0, #1
  STR   R0, [R4]

  CMP   R0, #100
  BLT   .Ldone

  MOVS  R0, #0
  STR   R0, [R4]

  LDR   R4, =sample_due
  MOVS  R0, #1
  STR   R0, [R4]

.Ldone:
  LDR   R4, =SCB_ICSR
  LDR   R0, =SCB_ICSR_PENDSTCLR
  STR   R0, [R4]

  POP   {R4,PC}

  .section .bss
  .align 2

accel_xyz_buffer:
  .space 6

  .align 2
accel_x_raw:
  .space 4
accel_y_raw:
  .space 4
accel_z_raw:
  .space 4

  .align 2
ms_counter:
  .space 4
sample_due:
  .space 4
accel_init_status:
  .space 4

x0:
  .space 4
y0:
  .space 4
x_filt:
  .space 4
y_filt:
  .space 4

  .section .rodata
  .align 2

led_masks:
  .word (1 << LD3_PIN)   @ N
  .word (1 << LD5_PIN)   @ NE
  .word (1 << LD7_PIN)   @ E
  .word (1 << LD9_PIN)   @ SE
  .word (1 << LD10_PIN)  @ S
  .word (1 << LD8_PIN)   @ SW
  .word (1 << LD6_PIN)   @ W
  .word (1 << LD4_PIN)   @ NW

  .equ DEADZONE, 168

  .end
