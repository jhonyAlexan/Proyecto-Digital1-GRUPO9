// Escenario de la simulacion de la consola (menu, tron y pelea): que se le hace
// con los mandos y que se espera de cada cuadro. Coordenadas como en menu.c y tron.c.

// --- menu
esperar_cuadros(2); volcar("j1_menu.txt");
revisar(pix(25, 48) == 4 && pix(47, 48) == 4, "menu: sin tramas, J1 y J2 en rojo");
revisar(pix(8, 12) == 7 && pix(8, 28) == 1, "menu: arranca con PELEA marcada");
j1b = 1; esperar_cuadros(4); j1b = 0; esperar_cuadros(2);
revisar(pix(8, 12) == 7 && pix(25, 48) == 4, "menu: sin mandos el boton no empieza nada");
mandos_on = 1; esperar_cuadros(6);
revisar(pix(25, 48) == 2 && pix(47, 48) == 2, "menu: con tramas, J1 y J2 en verde");
j1y = 8'h81; esperar_cuadros(6); j1y = 8'd0; esperar_cuadros(4); volcar("j2_menu_tron.txt");
revisar(pix(8, 28) == 7 && pix(8, 12) == 1, "menu: joystick abajo marca TRON");
revisar(sono(16'd308), "menu: al cambiar suena el clic de 220 Hz");

// --- tron (en la simulacion el 3, 2, 1 dura 20 cuadros y la pausa entre rondas 30)
j2b = 1; esperar_cuadros(4); j2b = 0; esperar_cuadros(4); volcar("j3_tron_cuenta.txt");
revisar(sono(16'd1230), "tron: al elegir suena el tono de 880 Hz");
revisar(pix(0, 40) == 6 && pix(63, 40) == 6 && pix(30, 7) == 6 && pix(30, 63) == 6,
        "tron: paredes amarillas alrededor de la arena");
revisar(pix(12, 35) == 7 && pix(51, 35) == 7, "tron: las dos motos en su sitio");
revisar(pix(16, 3) == 3 && pix(22, 3) == 3 && pix(46, 3) == 4 && pix(40, 3) == 4,
        "tron: 3 turbos de cada uno en el marcador");
hasta_pix(13, 35, 3, 60);  // arranca la carrera: J1 empieza a dejar estela
ciclo_antes = ciclo; esperar_cuadros(1);
$display("ciclos por cuadro en el tron: %0d (presupuesto a 27 MHz: 450000)", ciclo - ciclo_antes);
revisar(ciclo - ciclo_antes < 450000, "tron: un cuadro cabe en los 450 000 ciclos de 27 MHz");
esperar_cuadros(10);
revisar(pix(13, 35) == 3 && pix(50, 35) == 4, "tron: las motos avanzan dejando estela");
j1y = 8'd127; esperar_cuadros(4); j1y = 8'd0;   // J1 gira hacia arriba
j2a = 1; esperar_cuadros(9); j2a = 0;           // J2 sacude el mando (golpe de la IMU): turbo, y choca con la estela de J1
hasta_pix(16, 19, 3, 150); volcar("j4_tron_choque.txt");
revisar(pix(16, 19) == 3, "tron: J2 choca con la estela de J1, sale PUNTO J1");
revisar(contar(3, 26, 34) > 3, "tron: J1 giro hacia arriba (estela vertical)");
revisar(pix(46, 3) == 4 && pix(43, 3) == 4 && pix(40, 3) == 0, "tron: sacudir el mando prende el turbo (a J2 le quedan 2)");
revisar(pix(10, 1) == 0 && pix(11, 1) == 7 && pix(50, 1) == 7 && pix(51, 1) == 7,
        "tron: marcador 1 a 0");
revisar(sono(16'd154), "tron: al chocar suena el tono de 110 Hz");

// dos rondas mas: J2 baja y choca con la pared de abajo antes de llegar a J1
j2y = 8'h81;
hasta_pix(19, 23, 6, 600); j2y = 8'd0;   // espera el GANA amarillo
esperar_cuadros(2); volcar("j5_tron_gana.txt");
revisar(pix(19, 23) == 6 && pix(40, 23) == 3, "tron: J1 llega a 3 rondas, sale GANA J1");
revisar(sono(16'd732), "tron: al ganar suena el tono de 523 Hz");
j1b = 1; esperar_cuadros(45); j1b = 0; esperar_cuadros(4); volcar("j6_vuelve_menu.txt");
revisar(pix(25, 48) == 2 && pix(8, 28) == 7, "tron: mantener el boton vuelve al menu");

// --- pelea
j1y = 8'd127; esperar_cuadros(6); j1y = 8'd0; esperar_cuadros(2);
revisar(pix(8, 12) == 7, "menu: joystick arriba marca PELEA");
j1b = 1; esperar_cuadros(3); j1b = 0;
ciclo_antes = ciclo; esperar_cuadros(1);
$display("ciclos por cuadro en la pelea: %0d (presupuesto a 27 MHz: 450000)", ciclo - ciclo_antes);
revisar(ciclo - ciclo_antes < 450000, "pelea: un cuadro cabe en los 450 000 ciclos de 27 MHz");
j1x = 8'd127; esperar_cuadros(8); j1x = 8'd0; j1a = 1; esperar_cuadros(3); j1a = 0;
esperar_cuadros(2); volcar("j7_pelea.txt");
revisar(pix(2, 8) == 1 && pix(8, 8) == 1 && pix(46, 8) == 4 && pix(52, 8) == 4,
        "pelea: partida empezada, 3 vidas de cada uno");
revisar(rampas_bien > 0 && rampas_mal == 0, "el tono se apaga con VOL 32, 16 y 0");
