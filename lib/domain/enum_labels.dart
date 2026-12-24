import '../data/catalog/catalog_schema.g.dart';
import '../l10n/l10n.dart';

// What the lists of the shared catalog are called on the screen.

extension CoffeeFormLabel on CoffeeForm {
  String get label => switch (this) {
    CoffeeForm.wholeBean => l10n.wholeBean,
    CoffeeForm.ground => l10n.ground,
  };
}

extension RoastLevelLabel on RoastLevel {
  String get label => switch (this) {
    RoastLevel.light => l10n.roastLight,
    RoastLevel.mediumLight => l10n.roastMediumLight,
    RoastLevel.medium => l10n.roastMedium,
    RoastLevel.mediumDark => l10n.roastMediumDark,
    RoastLevel.dark => l10n.roastDark,
  };

  /// "Medium roast", where nothing else says that it is about the roast.
  String get roastLabel =>
      l10n.roastOf(l10n.localeName == 'en' ? label : label.toLowerCase());
}

extension ProcessMethodLabel on ProcessMethod {
  String get label => switch (this) {
    ProcessMethod.washed => l10n.processWashed,
    ProcessMethod.natural => l10n.processNatural,
    ProcessMethod.honey => l10n.processHoney,
    ProcessMethod.anaerobic => l10n.processAnaerobic,
    ProcessMethod.carbonicMaceration => l10n.processCarbonic,
    ProcessMethod.wetHulled => l10n.processWetHulled,
    ProcessMethod.experimental => l10n.processExperimental,
    ProcessMethod.other => l10n.processOther,
  };
}

extension SpeciesLabel on Species {
  String get label => switch (this) {
    Species.arabica => l10n.speciesArabica,
    Species.robusta => l10n.speciesRobusta,
    Species.arabicaRobusta => l10n.speciesBoth,
    Species.other => l10n.speciesOther,
  };
}

extension CompositionLabel on Composition {
  String get label => switch (this) {
    Composition.singleOrigin => l10n.singleOrigin,
    Composition.blend => l10n.blend,
  };
}

extension BrewTargetLabel on BrewTarget {
  String get label => switch (this) {
    BrewTarget.espresso => l10n.brewEspresso,
    BrewTarget.milk => l10n.brewMilk,
    BrewTarget.filter => l10n.brewFilter,
    BrewTarget.frenchPress => l10n.brewFrenchPress,
    BrewTarget.aeroPress => l10n.brewAeroPress,
    BrewTarget.moka => l10n.brewMoka,
    BrewTarget.coldBrew => l10n.brewColdBrew,
    BrewTarget.omni => l10n.brewOmni,
  };
}

extension CertificationLabel on Certification {
  String get label => switch (this) {
    Certification.organic => l10n.certOrganic,
    Certification.fairTrade => l10n.certFairtrade,
    Certification.rainforestAlliance => l10n.certRainforest,
    Certification.birdFriendly => l10n.certBirdFriendly,
    Certification.demeter => l10n.certDemeter,
  };
}

extension DecafMethodLabel on DecafMethod {
  String get label => switch (this) {
    DecafMethod.swissWater => l10n.decafSwissWater,
    DecafMethod.sugarcane => l10n.decafSugarcane,
    DecafMethod.co2 => l10n.decafCo2,
    DecafMethod.mountainWater => l10n.decafMountainWater,
    DecafMethod.methyleneChloride => l10n.decafMethylene,
    DecafMethod.other => l10n.decafOther,
  };
}

extension ContinentLabel on Continent {
  String get label => switch (this) {
    Continent.africa => l10n.continentAfrica,
    Continent.centralAmerica => l10n.continentCentralAmerica,
    Continent.southAmerica => l10n.continentSouthAmerica,
    Continent.asia => l10n.continentAsia,
    Continent.oceania => l10n.continentOceania,
  };
}
