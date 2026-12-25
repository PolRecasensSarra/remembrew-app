import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import 'duplicate_keys.dart';
import 'flavor_wheel.dart';

/// A tasting note the app knows in its three languages. Saved coffees keep the
/// note as it was picked or as the roaster wrote it; the app shows it in the
/// language in use.
@immutable
class TastingWord {
  const TastingWord(this.en, this.ca, this.es, [this._others = '']);

  /// The English word, which is also what gets saved when it is picked.
  final String en;
  final String ca;
  final String es;

  /// Other ways to write it (plurals, synonyms), separated by commas.
  final String _others;

  String get label => inLanguage(en: en, ca: ca, es: es);

  /// Every way to write it.
  Iterable<String> get spellings => [
    en,
    ca,
    es,
    if (_others.isNotEmpty) ..._others.split(','),
  ];
}

final Map<String, (TastingWord, FlavorCategory)> _bySpelling = {
  for (final MapEntry(key: category, value: words) in tastingWords.entries)
    for (final word in words)
      for (final spelling in word.spellings) normalizeText(spelling): (word, category),
};

(TastingWord, FlavorCategory)? _find(String note) => _bySpelling[normalizeText(note)];

/// The word behind [note], whatever the language, the accents and the
/// capitals; null when the app does not know it.
TastingWord? tastingWordOf(String note) => _find(note)?.$1;

/// [note] in the language of the app, or as it is written when unknown.
String noteLabel(String note) => tastingWordOf(note)?.label ?? note;

/// What two ways to write the same note have in common.
String noteKey(String note) => normalizeText(tastingWordOf(note)?.en ?? note);

/// How [note] is saved when the user types it: the known word, or as it is.
String savedNote(String note) => tastingWordOf(note)?.en ?? note;

/// [note] and what it is called in each language, to search by any of them.
Iterable<String> noteSpellings(String note) => [
  note,
  if (tastingWordOf(note) case final word?) ...[word.en, word.ca, word.es],
];

/// Each note once and in the language of the app.
List<String> noteLabels(Iterable<String> notes) => {for (final n in notes) noteLabel(n)}.toList();

/// The family of [note], or null when the app does not know it.
FlavorCategory? categoryOfTag(String note) => _find(note)?.$2;

/// The families of [notes].
Set<FlavorCategory> familiesOf(Iterable<String> notes) => {
  for (final n in notes) ?categoryOfTag(n),
};

@visibleForTesting
const tastingWords = {
  FlavorCategory.fruity: [
    TastingWord(
      'Berry',
      'Fruits del bosc',
      'Frutos del bosque',
      'berries,bayas,baies,fruta del bosque,forest fruits,wild berries',
    ),
    TastingWord('Blackberry', 'Mora', 'Mora', 'moras,mores,blackberries,golosina de mora'),
    TastingWord('Raspberry', 'Gerd', 'Frambuesa', 'gerds,frambuesas,raspberries'),
    TastingWord('Blueberry', 'Nabiu', 'Arándano', 'nabius,arandanos,blueberries'),
    TastingWord(
      'Cranberry',
      'Nabiu vermell',
      'Arándano rojo',
      'nabius vermells,arandanos rojos,cranberries',
    ),
    TastingWord(
      'Strawberry',
      'Maduixa',
      'Fresa',
      'maduixes,fresas,fresa madura,strawberries,maduixa madura',
    ),
    TastingWord(
      'Red fruits',
      'Fruits vermells',
      'Frutos rojos',
      'red fruit,fruta roja,frutas rojas,fruita vermella,red berries',
    ),
    TastingWord(
      'Yellow fruits',
      'Fruites grogues',
      'Frutas amarillas',
      'yellow fruit,fruta amarilla,fruita groga',
    ),
    TastingWord('Cherry', 'Cirera', 'Cereza', 'cireres,cerezas,cherries'),
    TastingWord('Black cherry', 'Cirera negra', 'Cereza negra', 'cerezas negras,cireres negres'),
    TastingWord('Surinam cherry', 'Pitanga', 'Pitanga', 'cereza de surinam,cirera de surinam'),
    TastingWord(
      'Redcurrant',
      'Grosella',
      'Grosella',
      'groselles,grosellas,red currant,grosella roja,grosella vermella',
    ),
    TastingWord(
      'Blackcurrant',
      'Grosella negra',
      'Grosella negra',
      'cassis,black currant,grosellas negras',
    ),
    TastingWord(
      'Citrus',
      'Cítrics',
      'Cítricos',
      'citric,citrico,citrics,fruta citrica,frutas citricas,frutos citricos,fruites citriques,citrus fruit,citrus fruits',
    ),
    TastingWord('Citrus peel', 'Pell de cítrics', 'Piel de cítricos', 'citrus zest'),
    TastingWord('Lemon', 'Llimona', 'Limón', 'limones,llimones'),
    TastingWord('Lemon peel', 'Pell de llimona', 'Piel de limón', 'lemon zest'),
    TastingWord('Candied lemon', 'Llimona confitada', 'Limón confitado'),
    TastingWord('Lemonade', 'Llimonada', 'Limonada'),
    TastingWord('Lemon pie', 'Pastís de llimona', 'Tarta de limón', 'lemon tart'),
    TastingWord('Orange', 'Taronja', 'Naranja', 'taronges,naranjas'),
    TastingWord('Orange peel', 'Pell de taronja', 'Piel de naranja', 'orange zest'),
    TastingWord('Blood orange', 'Taronja sanguina', 'Naranja sanguina'),
    TastingWord('Candied orange', 'Taronja confitada', 'Naranja confitada', 'naranja escarchada'),
    TastingWord(
      'Mandarin',
      'Mandarina',
      'Mandarina',
      'mandarinas,mandarines,tangerine,mandarin orange,mandarina dulce,clementine,clementina',
    ),
    TastingWord('Green mandarin', 'Mandarina verda', 'Mandarina verde'),
    TastingWord('Mandarin jam', 'Melmelada de mandarina', 'Mermelada de mandarina'),
    TastingWord('Kumquat', 'Kumquat', 'Kumquat'),
    TastingWord('Grapefruit', 'Aranja', 'Pomelo', 'pink grapefruit,pomelo rosa,aranja rosa,pomel'),
    TastingWord('Lime', 'Llima', 'Lima', 'limes,limas'),
    TastingWord(
      'Apple',
      'Poma',
      'Manzana',
      'pomes,manzanas,manzana golden,golden apple,poma golden',
    ),
    TastingWord('Red apple', 'Poma vermella', 'Manzana roja'),
    TastingWord('Green apple', 'Poma verda', 'Manzana verde'),
    TastingWord('Baked apple', 'Poma al forn', 'Manzana asada', 'manzana al horno'),
    TastingWord('Apple juice', 'Suc de poma', 'Zumo de manzana'),
    TastingWord('Apple compote', 'Compota de poma', 'Compota de manzana'),
    TastingWord('Pear', 'Pera', 'Pera', 'peres,peras'),
    TastingWord('Pear in syrup', 'Pera en almívar', 'Pera en almíbar'),
    TastingWord(
      'Caramelized pear',
      'Pera caramel·litzada',
      'Pera caramelizada',
      'peras caramelizadas,peres caramel·litzades',
    ),
    TastingWord('Peach', 'Préssec', 'Melocotón', 'pressecs,melocotones,durazno,peaches'),
    TastingWord('Flat peach', 'Paraguaià', 'Paraguayo', 'donut peach'),
    TastingWord('Nectarine', 'Nectarina', 'Nectarina', 'nectarinas,nectarines'),
    TastingWord('Apricot', 'Albercoc', 'Albaricoque', 'albercocs,albaricoques,apricots'),
    TastingWord(
      'Dried apricot',
      'Orellana',
      'Orejón',
      'orejones,orellanes,albaricoque seco,albercoc sec',
    ),
    TastingWord('Loquat', 'Nespra', 'Níspero', 'nisperos,nespres'),
    TastingWord('Persimmon', 'Caqui', 'Caqui', 'kaki'),
    TastingWord('Plum', 'Pruna', 'Ciruela', 'prunes fresques,ciruelas,plums,ciruela madura'),
    TastingWord('Red plum', 'Pruna vermella', 'Ciruela roja'),
    TastingWord('Yellow plum', 'Pruna groga', 'Ciruela amarilla', 'mirabelle'),
    TastingWord(
      'Stone fruit',
      'Fruita de pinyol',
      'Fruta de hueso',
      'frutas de hueso,stone fruits,fruites de pinyol',
    ),
    TastingWord('Grape', 'Raïm', 'Uva', 'uvas,grapes'),
    TastingWord('Black grape', 'Raïm negre', 'Uva negra', 'red grape,uva roja,uvas negras'),
    TastingWord('White grape', 'Raïm blanc', 'Uva blanca', 'uvas blancas'),
    TastingWord('Pineapple', 'Pinya', 'Piña', 'piña madura,pinya madura'),
    TastingWord('Roasted pineapple', 'Pinya a la brasa', 'Piña asada', 'grilled pineapple'),
    TastingWord('Mango', 'Mango', 'Mango', 'mangos,coulis de mango'),
    TastingWord('Dried mango', 'Mango deshidratat', 'Mango deshidratado'),
    TastingWord('Papaya', 'Papaia', 'Papaya'),
    TastingWord('Guava', 'Guaiaba', 'Guayaba'),
    TastingWord('Lychee', 'Litxi', 'Lichi', 'litchi,lichis'),
    TastingWord('Kiwi', 'Kiwi', 'Kiwi'),
    TastingWord('Melon', 'Meló', 'Melón', 'melones'),
    TastingWord('Green melon', 'Meló verd', 'Melón verde', 'honeydew'),
    TastingWord('Cantaloupe', 'Meló cantalup', 'Melón cantalupo', 'cantalupo'),
    TastingWord('Watermelon', 'Síndria', 'Sandía'),
    TastingWord('Banana', 'Plàtan', 'Plátano', 'platanos,banano'),
    TastingWord(
      'Passion fruit',
      'Maracujà',
      'Maracuyá',
      'fruta de la pasion,fruita de la passio,passionfruit',
    ),
    TastingWord('Granadilla', 'Granadilla', 'Granadilla'),
    TastingWord(
      'Tropical fruit',
      'Fruita tropical',
      'Fruta tropical',
      'tropical,frutas tropicales,frutos tropicales,tropical fruits,fruites tropicals',
    ),
    TastingWord('Coconut', 'Coco', 'Coco'),
    TastingWord('Coconut milk', 'Llet de coco', 'Leche de coco'),
    TastingWord('Pomegranate', 'Magrana', 'Granada'),
    TastingWord('Tamarind', 'Tamarinde', 'Tamarindo'),
    TastingWord('Bergamot', 'Bergamota', 'Bergamota'),
    TastingWord(
      'Raisin',
      'Pansa',
      'Pasa',
      'pansas,panses,pasas,raisins,pasas de uva,pasas golden,pasas sultanas,sultanas',
    ),
    TastingWord(
      'Prune',
      'Pruna seca',
      'Ciruela pasa',
      'ciruelas pasas,ciruela deshidratada,prunes seques,prunes',
    ),
    TastingWord('Fig', 'Figa', 'Higo', 'figues,higos,figs'),
    TastingWord('Dried fig', 'Figa seca', 'Higo seco', 'higos secos,figues seques'),
    TastingWord('Date', 'Dàtil', 'Dátil', 'datils,datiles,dates'),
    TastingWord('Dried berries', 'Fruits del bosc secs', 'Bayas deshidratadas'),
    TastingWord('Dried fruit', 'Fruita deshidratada', 'Fruta deshidratada'),
    TastingWord('Candied fruit', 'Fruita confitada', 'Fruta confitada'),
    TastingWord('Candied strawberry', 'Maduixa confitada', 'Fresa confitada'),
    TastingWord('Freeze-dried strawberry', 'Maduixa liofilitzada', 'Fresa liofilizada'),
    TastingWord('Strawberry jam', 'Melmelada de maduixa', 'Mermelada de fresa'),
    TastingWord('Candied blackberry', 'Mora confitada', 'Mora confitada'),
    TastingWord('Jam', 'Melmelada', 'Mermelada'),
    TastingWord('Fruit', 'Fruita', 'Fruta', 'frutas,fruites,fruits'),
    TastingWord('Fruity', 'Afruitat', 'Afrutado', 'afrutada,afruitada'),
    TastingWord('Ripe fruit', 'Fruita madura', 'Fruta madura'),
    TastingWord('Sweet fruit', 'Fruita dolça', 'Fruta dulce'),
  ],
  FlavorCategory.floral: [
    TastingWord('Floral', 'Floral', 'Floral', 'florals,florales'),
    TastingWord('Flowers', 'Flors', 'Flores', 'flor'),
    TastingWord('White flowers', 'Flors blanques', 'Flores blancas', 'flor blanca,white flower'),
    TastingWord('Wildflowers', 'Flors silvestres', 'Flores silvestres'),
    TastingWord('Jasmine', 'Gessamí', 'Jazmín', 'llessami'),
    TastingWord('Rose', 'Rosa', 'Rosa', 'rosas,roses'),
    TastingWord('Violet', 'Violeta', 'Violeta', 'violetas,violetes'),
    TastingWord('Chamomile', 'Camamilla', 'Manzanilla', 'camomila'),
    TastingWord(
      'Orange blossom',
      'Flor de taronger',
      'Azahar',
      'flor de azahar,flor de naranjo,tarongina,neroli',
    ),
    TastingWord('Almond blossom', "Flor d'ametller", 'Flor de almendro'),
    TastingWord('Elderflower', 'Flor de saüc', 'Flor de saúco'),
    TastingWord('Mallow', 'Malva', 'Malva'),
    TastingWord('Lavender', 'Lavanda', 'Lavanda', 'espigol'),
    TastingWord('Hibiscus', 'Hibisc', 'Hibisco'),
    TastingWord('Tea', 'Te', 'Té'),
    TastingWord('Black tea', 'Te negre', 'Té negro'),
    TastingWord('White tea', 'Te blanc', 'Té blanco'),
    TastingWord('Chai tea', 'Te chai', 'Té chai', 'chai'),
    TastingWord('Rooibos', 'Rooibos', 'Rooibos'),
    TastingWord('Earl grey', 'Earl Grey', 'Earl Grey'),
  ],
  FlavorCategory.sweet: [
    TastingWord('Caramel', 'Caramel', 'Caramelo', 'caramelos,caramel torrat,caramelo tostado'),
    TastingWord('Dulce de leche', 'Dulce de leche', 'Dulce de leche', 'manjar blanco'),
    TastingWord('Sweet', 'Dolç', 'Dulce', 'dulzor,dolça,sweetness,dolcor'),
    TastingWord('Sweet finish', 'Final dolç', 'Final dulce'),
    TastingWord('Sugary', 'Ensucrat', 'Azucarado'),
    TastingWord('Brown sugar', 'Sucre morè', 'Azúcar moreno', 'azucar morena'),
    TastingWord('Cane sugar', 'Sucre de canya', 'Azúcar de caña'),
    TastingWord('Sugar cane', 'Canya de sucre', 'Caña de azúcar', 'sugarcane'),
    TastingWord('White sugar', 'Sucre blanc', 'Azúcar blanco', 'azucar blanca'),
    TastingWord(
      'Muscovado sugar',
      'Sucre mascavat',
      'Azúcar mascabado',
      'azucar moscovado,muscovado,azucar mascabado',
    ),
    TastingWord('Panela', 'Panela', 'Panela'),
    TastingWord('Honey', 'Mel', 'Miel', 'meloso,honeyed'),
    TastingWord('Floral honey', 'Mel de flors', 'Miel floral', 'miel de flores'),
    TastingWord('Agave', 'Agave', 'Agave'),
    TastingWord('Syrup', 'Xarop', 'Sirope', 'almibar,almivar'),
    TastingWord('Golden syrup', 'Xarop daurat', 'Sirope dorado'),
    TastingWord('Maple syrup', "Xarop d'auró", 'Sirope de arce', 'jarabe de arce'),
    TastingWord('Molasses', 'Melassa', 'Melaza'),
    TastingWord('Caramelized', 'Caramel·litzat', 'Caramelizado'),
    TastingWord('Vanilla', 'Vainilla', 'Vainilla'),
    TastingWord('Toffee', 'Toffee', 'Toffee', 'tofe'),
    TastingWord('Butterscotch', 'Caramel de mantega', 'Caramelo de mantequilla'),
    TastingWord('Butter', 'Mantega', 'Mantequilla'),
    TastingWord('Cream', 'Nata', 'Nata'),
    TastingWord('Creamy', 'Cremós', 'Cremoso'),
    TastingWord('Dairy', 'Làctic', 'Lácteo'),
    TastingWord('Candy', 'Llaminadura', 'Golosina', 'golosinas,llaminadures'),
    TastingWord('Gummy sweets', 'Gominola', 'Gominola', 'gominolas,gominoles,gummy'),
    TastingWord('Lollipop', 'Piruleta', 'Piruleta'),
    TastingWord('Cotton candy', 'Cotó de sucre', 'Algodón de azúcar', 'candy floss,cotton-candy'),
    TastingWord('Cola', 'Cola', 'Cola'),
  ],
  FlavorCategory.nuttyCocoa: [
    TastingWord(
      'Chocolate',
      'Xocolata',
      'Chocolate',
      'xocolates,achocolatado,chocolate dulce,chocolatey,bombon de chocolate',
    ),
    TastingWord(
      'Dark chocolate',
      'Xocolata negra',
      'Chocolate negro',
      'chocolate oscuro,xocolata fosca,chocolate 70,chocolate 80',
    ),
    TastingWord('Milk chocolate', 'Xocolata amb llet', 'Chocolate con leche'),
    TastingWord('White chocolate', 'Xocolata blanca', 'Chocolate blanco'),
    TastingWord('Chocolate mousse', 'Mousse de xocolata', 'Mousse de chocolate'),
    TastingWord(
      'Brownie',
      'Brownie',
      'Brownie',
      'brownie de chocolate,brownie de xocolata,chocolate brownie',
    ),
    TastingWord('Cocoa', 'Cacau', 'Cacao', 'cacao puro,cacau pur'),
    TastingWord('Cocoa nibs', 'Nibs de cacau', 'Nibs de cacao', 'cacao nibs'),
    TastingWord('Bitter cocoa', 'Cacau amarg', 'Cacao amargo'),
    TastingWord('Nuts', 'Fruits secs', 'Frutos secos', 'nutty,nut'),
    TastingWord('Hazelnut', 'Avellana', 'Avellana', 'avellanas,avellanes,hazelnuts'),
    TastingWord('Roasted hazelnut', 'Avellana torrada', 'Avellana tostada', 'avellanas tostadas'),
    TastingWord('Almond', 'Ametlla', 'Almendra', 'almendras,ametlles,almonds'),
    TastingWord('Roasted almond', 'Ametlla torrada', 'Almendra tostada', 'almendras tostadas'),
    TastingWord(
      'Candied almond',
      'Ametlla garapinyada',
      'Almendra garrapiñada',
      'garrapiñadas,almendras garrapiñadas',
    ),
    TastingWord('Peanut', 'Cacauet', 'Cacahuete', 'cacahuetes,cacauets,peanuts'),
    TastingWord('Walnut', 'Nou', 'Nuez', 'nueces,nous,nuez de california,walnuts'),
    TastingWord('Roasted walnuts', 'Nous torrades', 'Nueces tostadas', 'nueces asadas'),
    TastingWord('Pecan', 'Nou pecana', 'Nuez pecana', 'nuez de pecan,pecan nut'),
    TastingWord('Pistachio', 'Festuc', 'Pistacho', 'pistatxo,pistachos'),
    TastingWord('Marzipan', 'Massapà', 'Mazapán'),
    TastingWord('Praline', 'Praliné', 'Praliné'),
    TastingWord('Hazelnut praline', "Praliné d'avellana", 'Praliné de avellana'),
    TastingWord('Nougat', 'Torró', 'Turrón'),
  ],
  FlavorCategory.spices: [
    TastingWord('Spices', 'Espècies', 'Especias', 'especiado,especiat,spicy,spice'),
    TastingWord('Sweet spices', 'Espècies dolces', 'Especias dulces'),
    TastingWord('Cinnamon', 'Canyella', 'Canela'),
    TastingWord('Clove', 'Clau', 'Clavo', "clavel d'especia,cloves"),
    TastingWord('Nutmeg', 'Nou moscada', 'Nuez moscada'),
    TastingWord('Cardamom', 'Cardamom', 'Cardamomo'),
    TastingWord('Anise', 'Anís', 'Anís'),
    TastingWord('Pepper', 'Pebre', 'Pimienta'),
    TastingWord('Black pepper', 'Pebre negre', 'Pimienta negra'),
    TastingWord('White pepper', 'Pebre blanc', 'Pimienta blanca'),
    TastingWord('Pink pepper', 'Pebre rosa', 'Pimienta rosa'),
    TastingWord('Ginger', 'Gingebre', 'Jengibre'),
    TastingWord('Pungent', 'Picant', 'Picante'),
  ],
  FlavorCategory.roasted: [
    TastingWord('Toasted', 'Torrat', 'Tostado'),
    TastingWord('Malt', 'Malt', 'Malta'),
    TastingWord('Cereal', 'Cereal', 'Cereal', 'cereales,cereals'),
    TastingWord('Grain', 'Gra', 'Grano'),
    TastingWord('Brown roast', 'Torrat fosc', 'Tostado oscuro'),
    TastingWord('Smoky', 'Fumat', 'Ahumado'),
    TastingWord('Tobacco', 'Tabac', 'Tabaco', 'hojas de tabaco,fulles de tabac'),
    TastingWord('Pipe tobacco', 'Tabac de pipa', 'Tabaco de pipa'),
    TastingWord('Wood and tobacco', 'Fusta i tabac', 'Madera y tabaco'),
    TastingWord('Burnt', 'Cremat', 'Quemado'),
    TastingWord('Biscuit', 'Galeta', 'Galleta', 'galletas,galetes,cookie'),
    TastingWord('Bread', 'Pa', 'Pan'),
  ],
  FlavorCategory.sourFermented: [
    TastingWord('Winey', 'Vinós', 'Vinoso', 'vino,vi,wine'),
    TastingWord('Chardonnay', 'Chardonnay', 'Chardonnay'),
    TastingWord('Sherry', 'Xerès', 'Jerez'),
    TastingWord('Whiskey', 'Whisky', 'Whisky'),
    TastingWord('Rum', 'Rom', 'Ron'),
    TastingWord('Rum raisins', 'Panses al rom', 'Pasas al ron', 'rum and raisin'),
    TastingWord('Liqueur', 'Licor', 'Licor', 'licoroso,licoros,boozy'),
    TastingWord('Rose liqueur', 'Licor de rosa', 'Licor de rosa'),
    TastingWord('Fermented', 'Fermentat', 'Fermentado'),
    TastingWord('Overripe', 'Massa madur', 'Demasiado maduro'),
    TastingWord('Kombucha', 'Kombutxa', 'Kombucha'),
    TastingWord('Yogurt', 'Iogurt', 'Yogur'),
    TastingWord('Blueberry yogurt', 'Iogurt de nabius', 'Yogur de arándanos'),
    TastingWord('Acetic', 'Acètic', 'Acético'),
    TastingWord('Sour', 'Àcid', 'Ácido'),
    TastingWord('Citric acid', 'Àcid cítric', 'Ácido cítrico'),
    TastingWord('Malic acid', 'Àcid màlic', 'Ácido málico'),
    TastingWord(
      'Gentle acidity',
      'Acidesa suau',
      'Acidez suave',
      'ligera acidez,acidesa lleugera,mild acidity',
    ),
    TastingWord('Alcohol', 'Alcohol', 'Alcohol'),
  ],
  FlavorCategory.greenVegetative: [
    TastingWord('Herbal', 'Herbes', 'Hierbas', 'herbaceo,herbaci'),
    TastingWord('Grassy', 'Herba fresca', 'Hierba fresca'),
    TastingWord('Lemongrass', 'Citronel·la', 'Hierba limón', 'limoncillo,citronela,lemon grass'),
    TastingWord('Rosemary', 'Romaní', 'Romero'),
    TastingWord('Hops', 'Llúpol', 'Lúpulo'),
    TastingWord('Green tea', 'Te verd', 'Té verde'),
    TastingWord('Pea', 'Pèsol', 'Guisante'),
    TastingWord('Peapod', 'Tavella', 'Vaina'),
    TastingWord('Beany', 'Llegum', 'Legumbre'),
    TastingWord('Under-ripe', 'Verd', 'Verde'),
    TastingWord('Hay-like', 'Fenc', 'Heno'),
    TastingWord('Olive oil', "Oli d'oliva", 'Aceite de oliva'),
    TastingWord('Fresh', 'Fresc', 'Fresco'),
    TastingWord('Mint', 'Menta', 'Menta', 'hierbabuena'),
  ],
  FlavorCategory.other: [
    TastingWord('Earthy', 'Terrós', 'Terroso', 'tierra,terra'),
    TastingWord('Woody', 'Fusta', 'Madera'),
    TastingWord('Cedar', 'Cedre', 'Cedro'),
    TastingWord('Balsamic', 'Balsàmic', 'Balsámico'),
    TastingWord('Leather', 'Cuir', 'Cuero'),
    TastingWord('Mineral', 'Mineral', 'Mineral'),
    TastingWord('Salty', 'Salat', 'Salado'),
    TastingWord('Papery', 'Paper', 'Papel'),
    TastingWord('Musty', 'Humitat', 'Humedad'),
    TastingWord('Intense', 'Intens', 'Intenso'),
    TastingWord('Dense body', 'Cos dens', 'Cuerpo denso'),
  ],
};
