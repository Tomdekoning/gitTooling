# ndepend: dode code vinden met NDepend

Twee NDepend-regels die dode code zoeken vanuit een WinForms-applicatie. De regel begint bij de forms en Sub Main en volgt van daaruit alles wat aangeroepen wordt. Wat zo niet bereikt wordt, is een kandidaat voor dode code.

- **Taal:** NDepend leest de gecompileerde DLL's, dus het werkt voor VB.NET en C#, ook door elkaar.
- **Over alle projecten heen:** een methode in een bibliotheek telt alleen als gebruikt als de applicatie er via een aanroepketen bij komt. `Public` maakt niets levend.
- **Niets uitvoeren:** NDepend analyseert alleen. Je hoeft de applicatie niet te starten.

## Waarom niet de standaardregels van NDepend

NDepend heeft zelf "Potentially Dead Methods" en "Potentially Dead Types". Die regels slaan alles over wat `Public` is, omdat een andere applicatie het zou kunnen aanroepen. In een applicatie met tientallen bibliotheekprojecten is bijna alles `Public`, dus die regels zien bijna niets. Ook vinden ze geen code die alleen elkaar aanroept (A roept B aan, B roept A aan, verder niemand).

Deze regel werkt andersom. Hij begint bij de startpunten en kijkt wat bereikbaar is. Alles wat de applicatie niet bereikt, staat in de lijst, ook als het `Public` is of in een cyclus zit.

## Inhoud

| Bestand | Wat het doet |
|---|---|
| `dode-code.ndrules` | de twee regels, als NDepend-regelbestand |
| `README.md` | deze uitleg |

De twee regels:

| Regel | Wat hij toont |
|---|---|
| Dode code: niet bereikbaar vanuit de forms | elke methode die vanuit de forms en Sub Main niet te bereiken is |
| Blinde vlekken: late binding en reflectie | methodes die iets via een naam aanroepen; wat daar vandaan komt, ziet de eerste regel niet |

## 1. Het NDepend-project

Maak een NDepend-project voor de applicatie en analyseer:

- de exe van de WinForms-applicatie;
- alle eigen DLL's die de applicatie gebruikt. Pak ze uit de bin-map van de applicatie: daar staan precies de DLL's die hij laadt.

Neem de PDB-bestanden mee (een Debug-build). Dan telt NDepend de regels code en kun je vanuit het resultaat naar de broncode springen.

Let op:

- **Elke eigen DLL moet erin, als applicatie-assembly.** Een eigen DLL die er niet in zit, ziet NDepend als third-party. Dan kijkt het niet in de code ervan: wat daarin dood is, zie je niet, en wat die DLL aanroept in andere eigen DLL's, telt niet als gebruik.
- **Geen testprojecten.** Code die alleen door tests gebruikt wordt, hoort in de lijst te komen.
- **Geen andere applicaties.** De Sub Main van elke exe in het project is een startpunt. Neem je een tweede applicatie mee, dan telt alles wat die gebruikt ook als levend.
- **Third-party DLL's** (DevExpress, Newtonsoft enz.) hoef je niet toe te voegen. NDepend neemt mee wat de applicatie ervan gebruikt.

Welke projecten de applicatie nodig heeft, zie je met `fdeps` (zie de README in de hoofdmap van gitTooling).

## 2. De regels toevoegen

**Als regelbestand (aanbevolen):** ga in NDepend naar Project Properties, Rules, en voeg bij de regelbestanden `dode-code.ndrules` toe vanuit je gitTooling-map, bijvoorbeeld:

```
C:\Users\<naam>\gitTooling\ndepend\dode-code.ndrules
```

Het project verwijst dan naar het bestand. Na `gpi` heb je dus automatisch de nieuwe versie.

**Of plakken:** open `dode-code.ndrules` in een editor. Kopieer de tekst tussen `<![CDATA[` en `]]>` en plak die in een nieuwe query in NDepend. Het resultaat verschijnt zodra de query compileert.

## 3. De time-out verhogen

NDepend stopt een query standaard na 2 seconden. Voor de eerste regel is dat bij een grote applicatie te kort, want hij loopt de hele aanroepgraaf door. Zet de time-out hoger, bijvoorbeeld op 60 seconden, bij Tools, Options, Code Query.

## 4. Eerst controleren

Draai de regel en controleer drie dingen voordat je de lijst gelooft:

1. **Een Click-handler die je zeker gebruikt, mag niet in de lijst staan.** Staan vrijwel alle `_Click`- en `_Load`-handlers erin, dan telt NDepend het koppelen van een handler (`Handles`, `AddHandler`) niet als aanroep. Zet dan `handlersAltijdLevend = true`.
2. **Een methode waarvan je zeker weet dat hij dood is, moet er wel in staan.**
3. **Bibliotheekcode moet erin kunnen voorkomen.** Zie je alleen methodes uit de exe, dan staan de eigen DLL's niet als applicatie-assembly in het project (zie stap 1).

## 5. Instellingen

Bovenaan de eerste regel staan drie schakelaars:

| Instelling | Standaard | Betekenis |
|---|---|---|
| `alleFormsAlsStart` | `true` | Elke Form is een startpunt. Veilig: ook forms die via reflectie of een menutabel opengaan, blijven levend. Zet je hem op `false`, dan begint de regel alleen bij Sub Main en `My.Application`. Dan zie je ook forms die nooit geopend worden, maar forms die via een naam opengaan, staan er dan ten onrechte in. |
| `propertiesViaReflectie` | `true` | `Public` properties van objecten die ergens aangemaakt worden, tellen als gebruikt. Databinding, de DataGridView, de PropertyGrid en serialisatie lezen properties via reflectie. |
| `handlersAltijdLevend` | `false` | Elke `Sub X(sender As Object, e As ...EventArgs)` telt als gebruikt. Alleen nodig als de controle in stap 4 dat zegt. |

Wil je een schakelaar anders zetten, plak de regel dan in je eigen project (stap 2) en pas hem daar aan. Pas je hem aan in het gekoppelde bestand, dan verander je je gitTooling-map, en dan kan `gpi` daarover struikelen.

## 6. Het resultaat lezen

NDepend groepeert de lijst per assembly, namespace en type. De kolommen:

| Kolom | Betekenis |
|---|---|
| `heleTypeDood` | `true`: niets van deze class wordt bereikt. De hele class is kandidaat. Deze staan bovenaan. |
| `regels` | aantal regels code (alleen met PDB's). Binnen elke groep staan de grootste methodes eerst. |
| `aangeroepenDoor` | wie deze methode wel aanroept. Die aanroepers zijn zelf ook dood, anders stond de methode niet in de lijst. |

Leg de lijst daarna naast de tweede regel. Roept een methode uit de lijst "Blinde vlekken" iets aan via een naam, dan kan wat daar aangeroepen wordt ten onrechte in de eerste lijst staan. In oude VB-code met `Option Strict Off` komt dat vaak voor.

## Wat de regel wel en niet ziet

**Wel:**

- aanroepen tussen alle assemblies in het project;
- overrides en interface-implementaties: wordt een virtuele methode of een interfacemethode aangeroepen, dan tellen alle implementaties als gebruikt;
- wat het framework aanroept zodra een object bestaat: `OnLoad`, `OnPaint`, `WndProc`, `Dispose`, `ToString`, `IComparer.Compare` enz.;
- static constructors, finalizers, lambda's, closures, async en iterators;
- VB `My.Forms.Form2` en `My.Application` (met `alleFormsAlsStart = false`).

**Niet:**

- late binding en reflectie: daarvoor is de tweede regel;
- namen in configuratie of in de database, zoals een menutabel met formnamen;
- code die alleen van buiten wordt aangeroepen: COM (`ComVisible`), andere applicaties, scripts;
- velden, constanten en enums: de regel toont alleen methodes, constructors en properties.

De regel is voorzichtig. Roept ergens iets `Object.ToString()` aan, dan tellen alle `ToString`-overrides als gebruikt. De lijst mist dus eerder iets dan dat hij te veel noemt, behalve bij de blinde vlekken.

## Samen met SmokeLog

`aop/instrument` (SmokeLog) meet wat er tijdens een test echt draait. Samen met deze regel krijg je drie groepen:

| NDepend | SmokeLog | Betekenis |
|---|---|---|
| niet bereikbaar | (nooit geraakt) | vrijwel zeker dood, behalve wat via de blinde vlekken wordt aangeroepen |
| bereikbaar | nooit geraakt | kan in principe draaien, maar doet het in de test niet. Uitzoeken voordat je het weghaalt. |
| bereikbaar | geraakt | in gebruik |

## Problemen

| Melding | Oplossing |
|---|---|
| De query stopt met een time-out | Zet de time-out hoger (stap 3). |
| Een compileerfout op een naam, zoals `OutterTypes` of `DeriveFrom` | Een andere NDepend-versie kan een naam anders hebben. Pas de regel aan; NDepend wijst de plek aan. |
| Vrijwel alle Click-handlers staan in de lijst | Zet `handlersAltijdLevend = true` (stap 4). |
| Vrijwel alles staat in de lijst | Er zijn geen startpunten gevonden. Staat de exe in het project, en zijn de forms afgeleid van `System.Windows.Forms.Form`? |
| Geen enkele methode uit een bibliotheek in de lijst | De eigen DLL's staan als third-party in het project. Voeg ze toe als applicatie-assembly (stap 1). |
