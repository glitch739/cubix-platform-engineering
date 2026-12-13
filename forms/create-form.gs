/**
 * Környezetigénylő Google Form létrehozása
 *
 * Használat:
 *   1. Nyisd meg: https://script.google.com  ->  Új projekt
 *   2. Töröld a minta kódot, másold be ezt a teljes fájlt, majd mentsd (Ctrl+S).
 *   3. Felül a függvénylistában válaszd ki: createEnvironmentRequestForm  ->  Futtatás
 *   4. Engedélyezd a hozzáférést (Google Forms, Google Sheets) a saját fiókodhoz.
 *   5. A Végrehajtási naplóban (Execution log) megjelenik a form szerkesztő- és kitöltő linkje,
 *      valamint a válaszokat gyűjtő táblázat linkje.
 *
 * A script minden futtatáskor ÚJ formot hoz létre – elég egyszer lefuttatni.
 */
function createEnvironmentRequestForm() {
  var form = FormApp.create('Új Kubernetes-környezet igénylése (AKS)');

  form.setDescription(
    'Ezzel az űrlappal fejlesztőcsapatok igényelhetnek új dev vagy sandbox környezetet. ' +
    'A platformcsapat a beküldés után e-mailben visszajelez.'
  );

  // --- Általános beállítások ---
  try {
    form.setEmailCollectionType(FormApp.EmailCollectionType.VERIFIED);
  } catch (e) {
    form.setCollectEmail(true); // régebbi API-hoz
  }
  form.setAllowResponseEdits(false);
  form.setProgressBar(true);
  form.setConfirmationMessage(
    'Köszönjük, az igénylésed beérkezett. A platformcsapat hamarosan felveszi veled ' +
    'a kapcsolatot a megadott e-mail-címen.'
  );

  var emailValidation = FormApp.createTextValidation()
    .setHelpText('Érvényes e-mail-címet adj meg.')
    .requireTextIsEmail()
    .build();

  var projectNameValidation = FormApp.createTextValidation()
    .setHelpText('Csak kisbetű, szám és kötőjel; 3–20 karakter, betűvel kezdődik.')
    .requireTextMatchesPattern('^[a-z][a-z0-9-]{1,18}[a-z0-9]$')
    .build();

  // --- 1. szakasz: Igénylő adatai ---
  // (Az igénylő e-mail-címét a form automatikusan rögzíti.)
  form.addTextItem()
    .setTitle('Igénylő neve')
    .setHelpText('Teljes név')
    .setRequired(true);

  form.addTextItem()
    .setTitle('Csapat neve')
    .setHelpText('Pl. „Payments csapat”')
    .setRequired(true);

  form.addTextItem()
    .setTitle('Technikai kapcsolattartó e-mail-címe (ha eltér)')
    .setHelpText('Kinek küldjük a hozzáférési adatokat?')
    .setValidation(emailValidation)
    .setRequired(false);

  // --- 2. szakasz: Projekt és környezet ---
  form.addPageBreakItem().setTitle('Projekt és környezet');

  form.addTextItem()
    .setTitle('Projekt rövid neve')
    .setHelpText('Csak kisbetű, szám és kötőjel, 3–20 karakter. Ebből képezzük a DNS-nevet ' +
                 'és az erőforrásneveket (pl. project-x).')
    .setValidation(projectNameValidation)
    .setRequired(true);

  form.addMultipleChoiceItem()
    .setTitle('Környezet típusa')
    .setHelpText('sandbox: rövid életű, kísérletezésre; dev: csapat szintű fejlesztői környezet')
    .setChoiceValues(['dev', 'sandbox'])
    .setRequired(true);

  form.addParagraphTextItem()
    .setTitle('Rövid leírás: mire kell a környezet?')
    .setHelpText('2–3 mondat')
    .setRequired(true);

  form.addTextItem()
    .setTitle('Alkalmazás(ok) neve')
    .setHelpText('Tájékoztató jellegű. A DNS-rekordot és a tanúsítványt a platform az Ingress alapján automatikusan létrehozza.')
    .setRequired(false);

  // --- 3. szakasz: Erőforrásigény ---
  form.addPageBreakItem().setTitle('Erőforrásigény');

  form.addMultipleChoiceItem()
    .setTitle('Várható terhelés / méret')
    .setHelpText('A platformcsapat ez alapján választ node-méretet')
    .setChoiceValues(['Kicsi (1 node)', 'Közepes (2–3 node)', 'Egyedi (leírás a következő kérdésben)'])
    .setRequired(true);

  form.addCheckboxItem()
    .setTitle('Szükséges kiegészítő szolgáltatások')
    .setChoiceValues(['Adatbázis', 'Container Registry hozzáférés', 'Key Vault',
                      'Storage Account', 'Egyik sem'])
    .setRequired(false);

  form.addParagraphTextItem()
    .setTitle('Egyéb erőforrás- vagy hálózati igény')
    .setHelpText('CPU/memória, belső hálózat, IP-korlátozás stb.')
    .setRequired(false);

  // --- 4. szakasz: Időtartam és költség ---
  form.addPageBreakItem().setTitle('Időtartam és költség');

  form.addDateItem()
    .setTitle('Szükséges kezdési dátum')
    .setRequired(true);

  form.addMultipleChoiceItem()
    .setTitle('Tervezett használati időtartam')
    .setHelpText('Lejárat után a környezetet egyeztetés mellett töröljük')
    .setChoiceValues(['1 hét', '2 hét', '1 hónap', '3 hónap', 'Határozatlan (csak dev)'])
    .setRequired(true);

  form.addTextItem()
    .setTitle('Költséghely / költségközpont')
    .setHelpText('Ha a szervezetnél szükséges')
    .setRequired(false);

  // --- 5. szakasz: Egyéb ---
  form.addPageBreakItem().setTitle('Egyéb');

  form.addParagraphTextItem()
    .setTitle('Egyéb megjegyzések')
    .setRequired(false);

  form.addCheckboxItem()
    .setTitle('Tudomásul veszem, hogy a környezet a megadott időtartam után törlésre kerülhet.')
    .setChoiceValues(['Tudomásul veszem'])
    .setRequired(true);

  // --- Válaszok egy Google Sheetbe ---
  var sheet = SpreadsheetApp.create('Környezetigénylések – válaszok');
  form.setDestination(FormApp.DestinationType.SPREADSHEET, sheet.getId());

  // --- Közzététel (újabb Google Forms esetén szükséges) ---
  try {
    form.setPublished(true);
  } catch (e) {
    Logger.log('A közzétételt kézzel kell elvégezni: a form szerkesztőjében „Közzététel” gomb.');
  }

  Logger.log('Form szerkesztése:  ' + form.getEditUrl());
  Logger.log('Form kitöltése:     ' + form.getPublishedUrl());
  Logger.log('Válaszok táblázata: ' + sheet.getUrl());
}
