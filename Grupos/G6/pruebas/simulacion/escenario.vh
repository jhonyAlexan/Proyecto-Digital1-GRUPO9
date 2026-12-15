// Escenario de la simulacion de pruebas.hex: que hacen los mandos y los botones,
// cuando se guardan los cuadros y que se espera de cada uno.
esperar_cuadros(2); volcar("p1_pantalla.txt");
revisar(pix(0, 0) == 7 && pix(63, 0) == 7 && pix(0, 63) == 7 && pix(63, 63) == 7,
        "prueba 1: marco blanco en las cuatro esquinas");
revisar(pix(14, 20) == 1 && pix(21, 20) == 2 && pix(28, 20) == 3 && pix(35, 20) == 4 &&
        pix(42, 20) == 5 && pix(49, 20) == 6 && pix(56, 20) == 7,
        "prueba 1: barras de colores 1 a 7 en orden");
revisar(pix(60, 4) == 1 && pix(3, 61) == 4 && pix(59, 61) == 2,
        "prueba 1: azul arriba a la derecha, rojo y verde abajo");
ciclo_antes = ciclo; esperar_cuadros(1);
$display("ciclos por cuadro: %0d", ciclo - ciclo_antes);
revisar(ciclo - ciclo_antes < 450000, "un cuadro cabe en los 450 000 ciclos de 27 MHz");
j1x = 8'd127; j1y = 8'd0; j1b = 1; j2x = 8'hC4; j2y = 8'd100; j2a = 1; mandos_on = 1;
botones = 4'b0100;
esperar_cuadros(4);
$display("J1 mantiene el boton: debe pasar a la prueba 2");
esperar_cuadros(6);
joy_estado = joy_estado | 32'h8;  // el periferico marca un error de checksum
esperar_cuadros(2); volcar("p2_entradas.txt");
$display("LED con el boton de J1 oprimido: %0d", led);
revisar(pix(14, 12) == 2 && pix(46, 12) == 2, "prueba 2: J1 y J2 conectados (verde)");
revisar(pix(28, 20) == 6, "prueba 2: B de J1 lleno (boton)");
revisar(pix(60, 29) == 4, "prueba 2: M de J2 lleno (golpe)");
revisar(pix(52, 52) == 6 && pix(36, 52) == 0, "prueba 2: solo el boton 3 de la consola oprimido");
revisar(pix(44, 60) == 4 && pix(36, 60) == 0, "prueba 2: ERROR de checksum en rojo y UART sin error");
revisar(led == 1'b1, "el LED de la placa se prende con el boton de J1");
revisar(leds_gpio[3:0] == 4'b0100, "los LEDs del GPIO repiten los botones");
j1b = 0; botones = 4'b0000; esperar_cuadros(3);
botones = 4'b0001; esperar_cuadros(2); botones = 4'b0000;  // boton 1: prueba 3
esperar_cuadros(17); volcar("p3_sonido.txt");
revisar(sono(16'd1230) && sono(16'd308) && sono(16'd154), "prueba 3: suenan 880, 220 y 110 Hz");
revisar(rampas_bien > 0 && rampas_mal == 0, "cada tono se apaga con VOL 32, 16 y 0");
botones = 4'b0001; esperar_cuadros(2); botones = 4'b0000; esperar_cuadros(2); volcar("p4_vuelve.txt");
revisar(pix(14, 20) == 1 && pix(56, 20) == 7, "el boton 1 vuelve de la prueba 3 a la prueba 1");
revisar(cambios_led > 0, "el LED de la placa cambia (el procesador corre)");
