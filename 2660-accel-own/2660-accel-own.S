@ Subroutines:
@ - endGame [DONE]
@ - randomLightPicker (And record it in memory) [DONE]
@ - reinitialiseTimer (for each different round) [DONE]
@ - buttonInt (use example from discovery and edit it to check all conditions for game
@             and increase score and decrease timer reset value if all conditions are met)
@ - nextLevel (called from buttonInt when the user passes the level)

  .syntax unified
  .cpu cortex-m4
  .fpu softvfp
  .thumb

  .global Main
  .global SysTick_Handler
  .global score
  .global time_start
  .global time_left

  .global endGame
  .global randomLightPicker
  .global reinitialiseTimer
  .global switchOnTilt
  .global accel_x_offset
  .global accel_y_offset
  .global targetLed

  .equ FLASH_PERIOD, 500
  .equ BLINK_PERIOD, 100
  .equ DEADZONE, 1000

  @ from discovery\accelerometer_dependencies\Drivers\BSP\stm32f3_discovery_accelerometer.c
  .extern BSP_ACCELERO_Init
  .extern BSP_ACCELERO_GetXYZ

  #include "definitions.S"

  .section .text
  .type Main, %function
Main:
  PUSH  {R4-R6,LR}

  @ setup timer variables 

  LDR     R4, =time_start
  LDR     R5, =15000
  STR     R5, [R4]
  
  LDR     R4, =time_left
  STR     R5, [R4]

  @ copied from 2510-blinky.S
  @ Enable GPIO port E by enabling its clock
  LDR     R4, =RCC_AHBENR
  LDR     R5, [R4]
  ORR     R5, R5, #(0b1 << (RCC_AHBENR_GPIOEEN_BIT))
  STR     R5, [R4]

  @ set all leds for output, clear bits 8-15 and sets to 01
  LDR     R4, =GPIOE_MODER
  LDR     R5, [R4]
  LDR     R6, =0x0000FFFF         
  AND     R5, R5, R6
  LDR     R6, =0x55550000
  ORR     R5, R5, R6
  STR     R5, [R4]

  @ turn off all leds
  LDR     R4, =GPIOE_ODR
  LDR     R5, [R4]
  LDR     R6, =0x0000FF00
  BIC     R5, R5, R6
  STR     R5, [R4]

  @ call driver to initialise accelerometer
  BL      BSP_ACCELERO_Init

  @ record initial values to use as true level
  LDR     R0, =accel_xyz_buffer
  BL      BSP_ACCELERO_GetXYZ

  LDR     R4, =accel_xyz_buffer
  LDRSH   R5, [R4, #0]
  LDRSH   R6, [R4, #2]

  LDR     R4, =accel_x_offset
  STR     R5, [R4]
  LDR     R4, =accel_y_offset
  STR     R6, [R4]

  @ Initialise the first countdown

  LDR     R4, =blink_countdown
  LDR     R5, =BLINK_PERIOD
  STR     R5, [R4]  

  @ Timer taken from 2590-game.S
  @ Configure SysTick Timer to generate an interrupt every 1ms

  LDR     R4, =SCB_ICSR             @ Clear any pre-existing interrupts
  LDR     R5, =SCB_ICSR_PENDSTCLR   @
  STR     R5, [R4]                  @

  LDR     R4, =SYSTICK_CSR          @ Stop SysTick timer
  LDR     R5, =0                    @   by writing 0 to CSR
  STR     R5, [R4]                  @   CSR is the Control and Status Register
  
  LDR     R4, =SYSTICK_LOAD         @ Set SysTick LOAD for 1ms delay
  LDR     R5, =7999                 @ Assuming 8MHz clock
  STR     R5, [R4]                  @ 

  LDR     R4, =SYSTICK_VAL          @   Reset SysTick internal counter to 0
  LDR     R5, =0x1                  @     by writing any value
  STR     R5, [R4]

  LDR     R4, =SYSTICK_CSR          @   Start SysTick timer by setting CSR to 0x7
  LDR     R5, =0x7                  @     set CLKSOURCE (bit 2) to system clock (1)
  STR     R5, [R4]                  @     set TICKINT (bit 1) to 1 to enable interrupts
                                    @     set ENABLE (bit 0) to 1
  BL      randomLightPicker

  @ wait for interrupt
Idle_Loop:
  B     Idle_Loop

  .type switchOnTilt, %function
switchOnTilt:
  PUSH    {R4-R8, LR}

  LDR     R0, =accel_xyz_buffer
  BL      BSP_ACCELERO_GetXYZ       @  update x, y, z values

  LDR     R4, =accel_xyz_buffer     @  read x, y values
  LDRSH   R0, [R4]
  LDRSH   R1, [R4, #2]
  
  LDR     R5, =accel_x_offset
  LDR     R6, =accel_y_offset
  LDR     R5, [R5]
  LDR     R6, [R6]


  SUB     R0, R0, R5                @ trueX = readX - xOffset;
  SUB     R1, R1, R6                @ trueY = readY - yOffset;

  MOV     R7, R0                    @ |x| = x;
  MOV     R8, R1                    @ |y| = y;

  CMP     R0, #0                    @ if(x < 0)
  BGE     .LpositiveX               @ {
  RSB     R7, R7, #0                @   |x| = -x;
.LpositiveX:                        @ }

  CMP     R1, #0                    @ if(y < 0)
  BGE     .LpositiveY               @ {
  RSB     R8, R8, #0                @   |y| = -y;
.LpositiveY:                        @ }

  CMP     R7, #DEADZONE             @ if(|x| < DEADZONE && |y| < DEADZONE)
  BGE     .LxOutsideDeadzone        @ {
  CMP     R8, #DEADZONE             @
  BGE     .LyOutsideDeadzone        @   do nothing  
  B       .LnoChange                @ } else {
 .LxOutsideDeadzone: 
 .LyOutsideDeadzone: 
  CMP     R7, R8, LSL #1            @       if(|x| < |y| * 2)
  BGT     .LeastOrWest              @       {
  CMP     R8, R7, LSL #1            @         if(|y| < |x| * 2) 
  BGT     .LnorthOrSouth            @         {

  CMP     R0, #0                    @           if(x >= 0)
  BLT     .LleftSide                @           {
  CMP     R1, #0                    @             if(y >= 0){
  BLT     .LnorthEast               @               break;
  B       .LsouthEast               @             }

.LleftSide:                         @           } else {
  CMP     R1, #0                    @               if(y >= 0){
  BLT     .LnorthWest               @                 break;
  B       .LsouthWest               @               }

.LnorthOrSouth:                     @           } else {
  CMP     R1, #0                    @               if(y > 0) {
  BLE     .Lnorth                   @                 break;
  B       .Lsouth                   @               }

.LeastOrWest:                       @       } else {
  CMP     R0, #0                    @           if(x > 0) {
  BLE     .Lwest                    @             break;
  B       .Least                    @           }

.LnorthEast:
  LDR     R2, =(1 << LD5_PIN)
  BL      Apply_LED
  B       .LnoChange

.LsouthEast:
  LDR     R2, =(1 << LD9_PIN)
  BL       Apply_LED
  B       .LnoChange


.LnorthWest:
  LDR     R2, =(1 << LD4_PIN)
  BL      Apply_LED
  B       .LnoChange

.LsouthWest:
  LDR     R2, =(1 << LD8_PIN)
  BL      Apply_LED
  B       .LnoChange

.Lnorth:
  LDR     R2, =(1 << LD3_PIN)
  BL      Apply_LED
  B       .LnoChange

.Lsouth:
  LDR     R2, =(1 << LD10_PIN)
  BL      Apply_LED
  B       .LnoChange

.Least:
  LDR     R2, =(1 << LD7_PIN)
  BL      Apply_LED
  B       .LnoChange

.Lwest:
  LDR     R2, =(1 << LD6_PIN)
  BL      Apply_LED


.LnoChange:                         @  }
  POP     {R4-R8, PC}


  .type Apply_LED, %function
Apply_LED:
  PUSH    {R4 - R6, LR}

  LDR     R4, =GPIOE_ODR
  LDR     R5, [R4]
  LDR     R6, =0x0000FF00
  BIC     R5, R5, R6
  ORR     R5, R5, R2
  STR     R5, [R4]

  POP     {R4 - R6, PC}

  .type reinitialiseTimer, %function
reinitialiseTimer: 
  PUSH    {R4-R7, LR}

  LDR     R4, =time_start
  LDR     R5, =time_left

  LDR     R6, [R4]

  LSR     R7, R6, #3
  SUB     R6, R6, R7

  STR     R6, [R4]
  STR     R6, [R5]

  POP     {R4-R7, PC}

  @ timer taken from 2590-game.S
  .type  SysTick_Handler, %function
SysTick_Handler:

  @ Keep stack 8-byte aligned before BL and preserve callee-saved regs.
  PUSH    {R4-R8, LR}

  LDR     R4, =blink_countdown      @ if (countdown != 0) {
  LDR     R5, [R4]                  @
  CMP     R5, #0                    @
  BEQ     .LelseFire                @

  SUB     R5, R5, #1                @   countdown = countdown - 1;
  STR     R5, [R4]                  @

  B       .LtimeCheck               @ }

.LelseFire:
  BL      switchOnTilt              @   calls every 100ms

  LDR     R4, =blink_countdown      @   countdown = BLINK_PERIOD;
  LDR     R5, =BLINK_PERIOD         @
  STR     R5, [R4]                  @  


.LtimeCheck:
  LDR     R4, =time_left
  LDR     R5, [R4]
  CMP     R5, #0
  BEQ     end

  SUB     R5, R5, #1
  STR     R5, [R4]

.LendIfDelay:                      
  LDR     R4, =SCB_ICSR             @ Clear (acknowledge) the interrupt
  LDR     R5, =SCB_ICSR_PENDSTCLR   @
  STR     R5, [R4]                  @

  @ Return from interrupt handler
  POP  {R4-R8, PC}


  @ Flash all leds to represent the score
  .type endGame, %function
endGame:                            @ endGame () {
  PUSH    {R4 - R6, LR}             @   // Save all register and LR values in system stack

  LDR     R4, =score                @   scoreAddressRegister = scoreAddress
  LDR     R5, [R4]                  @   score = word[scoreAddressRegister]
  MOV     R6, #0                    @   count = 0

.LwhileCountNotScore:               @   while (count != score)
  CMP     R5, R6                    @   {
  BEQ     .LlightsFlashed           @
  LDR     R2, =0x0000FF00           @     bitmask = 0x000000FF00
  BL      Apply_LED                 @     Apply_LED(bitmask)
  LDR     R0, FLASH_PERIOD          @     // Wait for 500 ms
  BL      delay_ms                  @     delay_ms(FLASH_PERIOD)  
  LDR     R2, =0x0                  @     bitmask = 0x0
  BL      Apply_LED                 @     Apply_LED(bitmask)
  LDR     R0, FLASH_PERIOD          @     // Wait for 500 ms
  BL      delay_ms                  @     delay_ms(FLASH_PERIOD) 
  ADD     R6, R6, #1                @     count = count + 1
  B       .LwhileCountNotScore      @   }
.LlightsFlashed:                    @ 

  POP     {R4 - R6, PC}             @   // Restore all register and LR values from system stack 
                                    @ }

.type randomLightPicker, %function
randomLightPicker:
  PUSH    {R4, R5, LR}
  MOV     R5, #10 
  LDR     R0, =accel_xyz_buffer
  BL      BSP_ACCELERO_GetXYZ       @  update x, y, z values

  LDR     R4, =accel_xyz_buffer     @  read x, y values
  LDRSH   R0, [R4]                  @  R0 = randomValue;
.Lreduci  ngWhile:
  CMP     R0, #7                    @  while(randomValue > 7)
  BLE     .LsingleRandomDigit       @  {
  MOV     R0, R0, LSR #3            @    random value = randomValue / 8;
  B       .LreducingWhile           @  }
.LsingleRandomDigit:
  ADD     R0, R0, #7                @    add offset for bits;
  MOV     R2, #1                    @    pin = 1 << randomNumber
  LSL     R2, R2, R0
  LDR     R4, =targetLed               
  STR     R2, [R4]
  POP     {R4, R5, PC}


.type delay_ms, %function
delay_ms:
  PUSH    {R4 - R5, LR}

  LDR     R4, =SYSTICK_CSR          @ Stop SysTick timer
  LDR     R5, =0                    @   by writing 0 to CSR
  STR     R5, [R4]                  @   CSR is the Control and Status Register
  
  LDR     R4, =SYSTICK_LOAD         @ Set SysTick LOAD for 1ms delay
  LDR     R5, =7999                 @ Assuming a 8MHz clock
  STR     R5, [R4]                  @ 
  
  LDR     R4, =SYSTICK_VAL          @ Reset SysTick internal counter to 0
  LDR     R5, =0x1                  @   by writing any value
  STR     R5, [R4]  

  LDR     R4, =SYSTICK_CSR          @ Start SysTick timer by setting CSR to 0x5
  LDR     R5, =0x5                  @   set CLKSOURCE (bit 2) to system clock (1)
  STR     R5, [R4]                  @   set ENABLE (bit 0) to 1

.LwhDelay:                          @ while (delay != 0) {
  CMP     R0, #0  
  BEQ     .LendwhDelay  
  
.Lwait:
  LDR     R5, [R4]                  @   Repeatedly load the CSR and check bit 16
  AND     R5, #0x10000              @   Loop until bit 16 is 1, indicating that
  CMP     R5, #0                    @     the SysTick internal counter has counted
  BEQ     .Lwait                    @     from 0x3E7F down to 0 and 1ms has elapsed 

  SUB     R0, R0, #1                @   delay = delay - 1
  B       .LwhDelay                 @ }

.LendwhDelay:

  LDR     R4, =SYSTICK_CSR          @ Stop SysTick timer
  LDR     R5, =0                    @   by writing 0 to CSR
  STR     R5, [R4]                  @   CSR is the Control and Status Register
  
  POP     {R4 - R5, PC}



  .section .data
targetLed:
  .space 4
accel_xyz_buffer:
  .space 8
accel_x_offset:
  .space 4
accel_y_offset:
  .space 4
blink_countdown:
  .space  4
score:
  .space 4
time_left:
  .space 4
time_start:
  .space 4
  .end
