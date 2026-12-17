# Roadmap

Ideeën voor later. Niets hiervan is gepland of toegezegd.

## CarPlay

Een echte CarPlay-app (eigen scherm in de auto) kan niet voor deze app:

- Apple geeft het CarPlay-entitlement alleen na aanvraag en alleen voor apps in een ondersteunde categorie: audio, communicatie, navigatie, laden van elektrische auto's, parkeren, snel eten bestellen of rijtaken. Een dashboard voor een eigen server valt daar niet onder.
- Het entitlement vereist een betaald Apple Developer-account en een provisioning-profiel waarin het is opgenomen; een opnieuw ondertekende (gesideloade) build kan het niet krijgen.

Wat wel kan: iOS 26 toont widgets op CarPlay. De kleine Servers-widget is daarom zo ontworpen dat hij ook zonder achtergrond en op afstand leesbaar is (grote status, één kleur, korte tekst). Voeg hem toe aan de widgets op het CarPlay-scherm.

## Andere ideeën

- **Bedieningselement in het Bedieningspaneel** (`ControlWidget`) of een **knop in een interactieve widget** die via een `AppIntent` een schijfcontrole start (`POST` naar de fleet-API), met bevestiging in de widget zelf.
- **Live Activity** voor een lopende update-ronde: voortgang (servers klaar / totaal) en de huidige stap op het vergrendelscherm en in het Dynamic Island, gestart als de app een lopende run ziet.
- **Widget voor de Apps-tab**: snelle links naar de meestgebruikte webapps.
- **Meldingen** bij een mislukte update of een volle schijf, zodra de backend pushmeldingen kan sturen.
