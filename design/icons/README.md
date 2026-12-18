Fuentes de los iconos propios (RemembrewIcons). Para regenerar la fuente:
pip install picosvg fonttools skia-pathops
python pico.py ../svg /tmp/pico
python font.py /tmp/pico ../../../assets/fonts/RemembrewIcons.ttf map.json
Los códigos se asignan por orden alfabético del nombre del SVG desde U+E000: al añadir uno, revisa lib/core/remembrew_icons.dart.
