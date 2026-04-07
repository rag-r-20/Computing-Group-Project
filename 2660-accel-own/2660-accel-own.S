@ Subroutines:
@ - endGame [DONE]
@ - randomLightPicker (And record it in memory) [DONE]
@ - reinitialiseTimer (for each different round) [DONE]
@ - buttonInt (use example from discovery and edit it to check all conditions for game [DONE]
@             and increase score and decrease timer reset value if all conditions are met)
@ - nextLevel (called from buttonInt when the user passes the level) [DONE]

  .syntax unified
  .cpu cortex-m4
  .fpu softvfp
  .thumb

  .global Main
  .global SysTick_Handler
  .global EXTI0_IRQHandler
  .global accel_x_offset
  .global accel_y_offset

  .equ FLASH_PERIOD, 500
  .equ BLINK_PERIOD, 100
  .equ DEADZONE, 1000

  @ dependencies taken from:
  @ https://github.com/STMicroelectronics/STM32CubeF3
  @ \Drivers\BSP\stm32f3_discovery_accelerometer.c
  .extern BSP_ACCELERO_Init
  .extern BSP_ACCELERO_GetXYZ

  #include "definitions.S"

  .section .text
  .type Main, %function
Main:
  PUSH  {R4 - R6, LR}

  @ setup timer variables 
  LDR     R4, =time_start             @ TIME_START = 15000 (15 seconds);
  LDR     R5, =15000
  STR     R5, [R4]
  
  LDR     R4, =time_left              @ TIME_LEFT = TIME_START;
  STR     R5, [R4]

  @ copied from 2510-blinky.S
  @ Enable GPIO port E by enabling its clock
  LDR     R4, =RCC_AHBENR
  LDR     R5, [R4]
  ORR     R5, R5, #(0b1 << (RCC_AHBENR_GPIOEEN_BIT))
  STR     R5, [R4]

  @ set all leds for output, clear bits 8-15 and sets 16-31 to 01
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
  LDRSH   R5, [R4]                  @ xValue = accel_xyz[0];
  LDRSH   R6, [R4, #2]              @ yValue = accel_xyz[1];

  LDR     R4, =accel_x_offset       @ xOffset = xValue;
  STR     R5, [R4]
  LDR     R4, =accel_y_offset       @ yOffset = yValue;
  STR     R6, [R4]


  @ Timer taken from 2590-game.S
  @ Initialise the first countdown

  LDR     R4, =blink_countdown
  LDR     R5, =BLINK_PERIOD
  STR     R5, [R4]  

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

  @ pushbutton config taken from 2540-buttonint.S
  @ Configure USER pushbutton (GPIO Port A Pin 0 on STM32F3 Discovery
  @   kit) to use the EXTI0 external interrupt signal
  @ Determined by bits 3..0 of the External Interrrupt Control
  @   Register (EXTIICR)
  @ STM32F303 Reference Manual 12.1.3 (pg. 249)
  LDR     R4, =SYSCFG_EXTIICR1
  LDR     R5, [R4]
  BIC     R5, R5, #0b1111
  STR     R5, [R4]

  @ Enable (unmask) interrupts on external interrupt EXTI0
  @ EXTI0 corresponds to bit 0 of the Interrupt Mask Register (IMR)
  @ STM32F303 Reference Manual 14.3.1 (pg. 297)
  LDR     R4, =EXTI_IMR
  LDR     R5, [R4]
  ORR     R5, R5, #1
  STR     R5, [R4]

  @ Set falling edge detection on EXTI0
  @ EXTI0 corresponds to bit 0 of the Falling Trigger Selection
  @   Register (FTSR)
  @ STM32F303 Reference Manual 14.3.4 (pg. 298)
  LDR     R4, =EXTI_FTSR
  LDR     R5, [R4]
  ORR     R5, R5, #1
  STR     R5, [R4]

  @ Enable NVIC interrupt channel (Nested Vectored Interrupt Controller)
  @ EXTI0 corresponds to NVIC channel #6
  @ Enable channels using the NVIC Interrupt Set Enable Register (ISER)
  @ Writing a 1 to a bit enables the corresponding channel
  @ Writing a 0 to a bit has no effect
  @ STM32 Cortex-M4 Programming Manual 4.3.2 (pg. 210)
  LDR     R4, =NVIC_ISER
  MOV     R5, #(1<<6)
  STR     R5, [R4]


  BL      randomLightPicker

  @ wait for interrupt
Idle_Loop:
  B     Idle_Loop

  .type switchOnTilt, %function
switchOnTilt:                       @ switchOnTilt() {
  PUSH    {R4 - R8, LR}             @   // Save register and LR values in System Stack

  LDR     R0, =accel_xyz_buffer     @   BSP_ACCELERO_GetXYZ(accel_xyz_buffer);
  BL      BSP_ACCELERO_GetXYZ       

  LDR     R4, =accel_xyz_buffer     @   R4 = accel_xyz_buffer[];
  LDRSH   R0, [R4]                  @   xValue = accel_xyz_buffer[0];
  LDRSH   R1, [R4, #2]              @   yValue = accel_xyz_buffer[1];
  
  LDR     R5, =accel_x_offset       @   xOffset;
  LDR     R5, [R5]     
  LDR     R6, =accel_y_offset       @   yOffset;
  LDR     R6, [R6]

  SUB     R0, R0, R5                @   trueX = xValue - xOffset;
  SUB     R1, R1, R6                @   trueY = yValue - yOffset;

  MOV     R7, R0                    @   mod(x) = x;
  MOV     R8, R1                    @   mod(y) = y;

  CMP     R0, #0                    @   if(x < 0)
  BGE     .LpositiveX               @   {
  RSB     R7, R7, #0                @     mod(x) = -x;
.LpositiveX:                        @   }

  CMP     R1, #0                    @   if(y < 0)
  BGE     .LpositiveY               @   {
  RSB     R8, R8, #0                @     mod(y) = -y;
.LpositiveY:                        @   }

  CMP     R7, #DEADZONE             @   if(mod(x) < DEADZONE && mod(y) < DEADZONE)
  BGE     .LxOutsideDeadzone        @   {
  CMP     R8, #DEADZONE             @     // do nothing
  BGE     .LyOutsideDeadzone        @       
  B       .LnoChange                @   } 
 .LxOutsideDeadzone:                @   else 
 .LyOutsideDeadzone:                @   {
  CMP     R7, R8, LSL #1            @     if(mod(x) < mod(y) * 2)
  BGT     .LeastOrWest              @     {
  CMP     R8, R7, LSL #1            @       if(mod(y) < mod(x) * 2) 
  BGT     .LnorthOrSouth            @       {
  CMP     R0, #0                    @         if(x >= 0)
  BLT     .LleftSide                @         {
  CMP     R1, #0                    @           if(y >= 0) {
  BLT     .LnorthEast               @             break;
  B       .LsouthEast               @           }
                                    @         }
.LleftSide:                         @         else {
  CMP     R1, #0                    @           if(y >= 0) {
  BLT     .LnorthWest               @             break;
  B       .LsouthWest               @           }
                                    @         }
                                    @       }
.LnorthOrSouth:                     @       else {
  CMP     R1, #0                    @         if(y > 0) {
  BLE     .Lnorth                   @           break;
  B       .Lsouth                   @         }
                                    @       }
                                    @     }
.LeastOrWest:                       @     else {
  CMP     R0, #0                    @       if(x > 0) {
  BLE     .Lwest                    @         break;
  B       .Least                    @       }
                                    @     }
                                    @   }
.LnorthEast:                        @
  LDR     R2, =(1 << LD5_PIN)       @   bitMask = (1 << LD5_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
  B       .LnoChange                @   break;

.LsouthEast:
  LDR     R2, =(1 << LD9_PIN)       @   bitMask = (1 << LD9_PIN)
  BL       Apply_LED                @   Apply_LED(bitmask)
  B       .LnoChange                @   break;


.LnorthWest:
  LDR     R2, =(1 << LD4_PIN)       @   bitMask = (1 << LD4_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
  B       .LnoChange                @   break;

.LsouthWest:
  LDR     R2, =(1 << LD8_PIN)       @   bitMask = (1 << LD8_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
  B       .LnoChange                @   break;

.Lnorth:
  LDR     R2, =(1 << LD3_PIN)       @   bitMask = (1 << LD3_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
  B       .LnoChange                @   break;

.Lsouth:
  LDR     R2, =(1 << LD10_PIN)      @   bitMask = (1 << LD10_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
  B       .LnoChange                @   break;

.Least:
  LDR     R2, =(1 << LD7_PIN)       @   bitMask = (1 << LD7_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
  B       .LnoChange                @   break;

.Lwest:
  LDR     R2, =(1 << LD6_PIN)       @   bitMask = (1 << LD6_PIN)
  BL      Apply_LED                 @   Apply_LED(bitmask)
.LnoChange:                         @ 
  POP     {R4 - R8, PC}             @   // Restore register and LR values from system stack
                                    @ }


  .type Apply_LED, %function
Apply_LED:                          @ Apply_LED(bitMask) {
  PUSH    {R4 - R6, LR}             @   // Save register and LR values in System Stack

  LDR     R4, =GPIOE_ODR            @   // Read GPIOE_ODR
  LDR     R5, [R4]                  @
  LDR     R6, =0x0000FF00           @   // Clears all LEDs
  BIC     R5, R5, R6                @   // to 0
  ORR     R5, R5, R2                @   // Turn on userLED
  LDR     R6, =targetLed            @   // Load and turn on targetLED
  LDR     R6, [R6]                  @   
  ORR     R5, R5, R6                @   // Set userLED and targetLED bits to 1 (Modify)
  STR     R5, [R4]                  @   // Write new value to GPIOE_ODR

  POP     {R4 - R6, PC}             @   // Restore register and LR values from system stack
                                    @ }

  .type reinitialiseTimer, %function
reinitialiseTimer:                  @ reinitialiseTimer() { 
  PUSH    {R4 - R7, LR}             @   // Save register and LR values in System Stack

  LDR     R4, =time_start           @   R4 = timeStartAddress
  LDR     R5, =time_left            @   R5 = timeLeftAddress
  LDR     R6, [R4]                  @   timeStart = word[timeStartAddress]

  LSR     R7, R6, #3                @   timeReduction = timeStart / 8
  SUB     R6, R6, R7                @   newTimeStart  = timeStart - timeReduction

  STR     R6, [R4]                  @   word[timeStartAddress] = newTimeStart
  STR     R6, [R5]                  @   word[timeLeftAddress] = newTimeStart

  POP     {R4 - R7, PC}             @   // Restore register and LR values from system stack
                                    @ }

  @ timer taken from 2590-game.S
  .type  SysTick_Handler, %function
SysTick_Handler:
  @ Keep stack 8-byte aligned before BL and preserve callee-saved regs.
  PUSH    {R4 - R8, LR}             @   // Save register and LR values in System Stack

  LDR     R4, =blink_countdown      @   if (countdown != 0) {
  LDR     R5, [R4]                  @
  CMP     R5, #0                    @
  BEQ     .LelseFire                @

  SUB     R5, R5, #1                @     countdown = countdown - 1;
  STR     R5, [R4]                  @

  B       .LtimeCheck               @   }

.LelseFire:
  BL      switchOnTilt              @   calls every 100ms

  LDR     R4, =blink_countdown      @   countdown = BLINK_PERIOD;
  LDR     R5, =BLINK_PERIOD         @
  STR     R5, [R4]                  @  


.LtimeCheck:
  LDR     R4, =time_left            @   load time_left address
  LDR     R5, [R4]                  @   load time_left value
  CMP     R5, #0                    @   if (time == 0) {
  BEQ     endGame                   @     branch to endGame if so as player has lost

  SUB     R5, R5, #1                @   else {
  STR     R5, [R4]                  @     subtract one from timer and store back in memory
                                    @   }

.LendIfDelay:                      
  LDR     R4, =SCB_ICSR             @   Clear (acknowledge) the interrupt
  LDR     R5, =SCB_ICSR_PENDSTCLR   @
  STR     R5, [R4]                  @

  @ Return from interrupt handler
  POP     {R4 - R8, PC}             @   // Restore register and LR values from system stack
                                    @ }

@ External interrupt line 0 (EXTI0) interrupt handler
@
  .type  EXTI0_IRQHandler, %function
EXTI0_IRQHandler:
  PUSH    {R4 - R7 ,LR}

  LDR     R4, =targetLed            @ loads mask with target bit set
  LDR     R4, [R4]
  LDR     R5, =GPIOE_ODR            @ loads moderator and clears all non-led bits 
  LDR     R5, [R5]
  LDR     R7, =0xFFFF00FF
  BIC     R6, R5, R7
  @ Tell microcontroller that we have handled the EXTI0 interrupt
  @ By writing a 1 to bit 0 of the EXTI Pending Register (PR)
  @ (Writing 0s to bits has no effect)
  @ STM32F303 Reference Manual 14.3.6 (pg. 299)
  LDR     R7, =EXTI_PR              @ Clear (acknowledge) the interrupt
  MOV     R5, #(1<<0)               @
  STR     R5, [R7]                  @

  CMP     R6, R4                    @ compares set bits to target led
  BNE     endGame                   @ if not same end
  BL      nextLevel

  @ Return from interrupt handler
  POP     {R4 - R7, PC}

  .type nextLevel, %function
nextLevel:                          @ nextLevel() { 
  PUSH    {R4, R5, LR}              @   // Save register and LR values in System Stack

  BL      randomLightPicker         @   // choose new target Led
  LDR     R4, =score                @   R4 = scoreAddr
  LDR     R5, [R4]                  @   score = word[scoreAddr]
  ADD     R5, R5, #1                @   score++
  STR     R5, [R4]                  @   word[scoreAddr] = score
  BL      reinitialiseTimer         @   // restart timer

  POP     {R4, R5, PC}              @   // Restore register and LR values from system stack
                                    @ }

  @ Flash all leds to represent the score
  .type endGame, %function
endGame:                            @ endGame () {
  PUSH    {R4 - R6, LR}             @   // Save register and LR values in System Stack

  MOV     R5, #0
  LDR     R4, =targetLed            @   targetLed = none;
  STR     R5, [R4]


  LDR     R4, =score                @   scoreAddressRegister = scoreAddress
  LDR     R5, [R4]                  @   score = word[scoreAddressRegister]
  MOV     R6, #0                    @   count = 0

.LwhileCountNotScore:               @   while (count != score)
  CMP     R5, R6                    @   {
  BEQ     .LlightsFlashed           @
  LDR     R2, =0x0000FF00           @     bitmask = 0x000000FF00
  BL      Apply_LED                 @     Apply_LED(bitmask)
  LDR     R0, =FLASH_PERIOD         @     // Wait for 500 ms
  BL      delay_ms                  @     delay_ms(FLASH_PERIOD)  
  LDR     R2, =0x0                  @     bitmask = 0x0
  BL      Apply_LED                 @     Apply_LED(bitmask)
  LDR     R0, =FLASH_PERIOD         @     // Wait for 500 ms
  BL      delay_ms                  @     delay_ms(FLASH_PERIOD) 
  ADD     R6, R6, #1                @     count = count + 1
  B       .LwhileCountNotScore      @   }
.LlightsFlashed:                    @
  LDR     R2, =0x0000FF00           @     bitmask = 0x000000FF00
  BL      Apply_LED                 @     Apply_LED()
  B       end                       @     end Game;

  POP     {R4 - R6, PC}             @   // Restore all register and LR values from system stack 
                                    @ }

.type randomLightPicker, %function
randomLightPicker:                  @ randomLightPicker() {
  PUSH    {R4, R5, LR}              @   // Save register and LR values in System Stack

  LDR     R4, =blink_countdown      @   // load pseudo-random value;

.LsameLightRetry:
  LDR     R4, [R4]                  @   // read value (pseudo-random value)
  AND     R4, R4, #7                @   random value = randomValue % 7;      // (Gives random value 0-7)

  ADD     R4, R4, #8                @   pin = randomValue + offset;
  MOV     R2, #1                    @   pinMask = 1 << (8 + randomNumber)
  LSL     R2, R2, R4
  LDR     R4, =targetLed            @   targetLed = pinMask;
  LDR     R5, [R4]
  CMP     R5, R2                    @   // load last LED from last level
  BEQ     .LsameLightRetry          @   if (new_LED == last_LED){                                  
  STR     R2, [R4]                  @      rerun branch for different LED
                                    @   }
                                    @   // store new unique LED picked 
  POP     {R4, R5, PC}              @   // Restore register and LR values from System Stack
                                    @ }
  end:

  @ Copied from 2520-blinkypoll.S:
.type delay_ms, %function
delay_ms:
  PUSH    {R4 - R5, LR}             @  // Save register and LR values in System Stack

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
