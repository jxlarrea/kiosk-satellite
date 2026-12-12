// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'ui_strings.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class UiStringsFr extends UiStrings {
  UiStringsFr([String locale = 'fr']) : super(locale);

  @override
  String get aboutApp => 'Application';

  @override
  String get aboutVersion => 'Version de l\'application';

  @override
  String get aboutBuild => 'Build';

  @override
  String get aboutPackage => 'Package';

  @override
  String get aboutAttribution => 'Attribution';

  @override
  String get aboutAuthor => 'Auteur';

  @override
  String get aboutWebsite => 'Site web';

  @override
  String get aboutSourceCode => 'Code source';

  @override
  String get aboutLicense => 'Licence';

  @override
  String get aboutLicenseSummary =>
      'Kiosk Satellite est gratuit pour un usage personnel et non commercial. Il est distribué sous licence CC BY-NC-ND 4.0 : vous pouvez l\'utiliser et le partager, mais l\'usage commercial de l\'application et la redistribution de versions modifiées ne sont pas autorisés. Les plugins indépendants bénéficient d\'une autorisation supplémentaire selon PLUGIN-EXCEPTION.md.';

  @override
  String get aboutLocalizationCredits => 'Crédits de traduction';

  @override
  String get aboutLocalizationCreditsHint => 'Contributeurs par langue';

  @override
  String get aboutCheckNow => 'Vérifier les mises à jour maintenant';

  @override
  String get aboutChecking => 'Vérification…';

  @override
  String get aboutCheckFailed =>
      'Échec de la vérification des mises à jour. L\'appareil peut-il joindre GitHub ?';

  @override
  String get aboutOverlayMissing =>
      'Autorisation « Affichage par-dessus d\'autres applications » manquante';

  @override
  String get aboutOverlayHelp =>
      'Sans elle, l\'application ne peut pas se rouvrir après une mise à jour. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String aboutDownloadProgress(String percent) {
    return 'Téléchargement… $percent %';
  }

  @override
  String aboutDownloadFailed(String error) {
    return 'Échec de la mise à jour : $error';
  }

  @override
  String get aboutAlreadyCurrent => 'Déjà à jour';

  @override
  String get aboutInstallHelp =>
      'Le téléchargement s\'exécute sur la tablette ; l\'installation doit être confirmée sur l\'écran de la tablette.';

  @override
  String get aboutSystem => 'Système';

  @override
  String get aboutSystemVersion => 'Version de la ROM';

  @override
  String get aboutSystemVerifying => 'Vérification…';

  @override
  String get aboutSystemInstalling => 'Installation…';

  @override
  String get aboutSystemRestartHelp =>
      'L\'appareil redémarre deux fois pour installer la mise à jour et reste hors ligne quelques minutes.';

  @override
  String get aboutSystemManual => 'Nouvelle image disponible';

  @override
  String aboutSystemManualHelp(String version) {
    return 'La version $version de la nouvelle image de l\'Echo Dot s\'installe à la main, pas comme une mise à jour.';
  }

  @override
  String get alarmsTitle => 'Alarmes';

  @override
  String get alarmsSetAnAlarm => 'Régler une alarme';

  @override
  String get alarmsNone => 'Aucune alarme';

  @override
  String get alarmsDone => 'Terminé';

  @override
  String get alarmsRepeat => 'Répéter';

  @override
  String get alarmsLabel => 'Libellé';

  @override
  String get alarmsAddLabel => 'Ajouter un libellé';

  @override
  String get alarmsTone => 'Sonnerie d\'alarme';

  @override
  String get alarmsSunrise => 'Lever du soleil';

  @override
  String get alarmsDefaultTone => 'Par défaut';

  @override
  String get alarmsBuiltInTone => 'Alarme intégrée';

  @override
  String get alarmsSoundsFolder => 'Dossier des sons';

  @override
  String get alarmsToday => 'Aujourd\'hui';

  @override
  String get alarmsTomorrow => 'Demain';

  @override
  String get alarmsOnce => 'Une fois';

  @override
  String get alarmsEveryDay => 'Tous les jours';

  @override
  String get alarmsWeekdays => 'En semaine';

  @override
  String get alarmsWeekends => 'Le week-end';

  @override
  String alarmsSnoozedUntil(String time) {
    return 'Reportée jusqu\'à $time';
  }

  @override
  String get alarmsSnooze => 'Reporter';

  @override
  String get alarmsStop => 'Arrêter';

  @override
  String get alarmsDefaultLabel => 'Alarme';

  @override
  String get alarmsSetToast => 'Alarme réglée';

  @override
  String alarmsRingsIn(String duration) {
    return 'Sonne dans $duration';
  }

  @override
  String alarmsDurationHoursMinutes(String hours, String minutes) {
    return '$hours h $minutes min';
  }

  @override
  String alarmsDurationHours(String hours) {
    return '$hours h';
  }

  @override
  String alarmsDurationMinutes(String minutes) {
    return '$minutes min';
  }

  @override
  String alarmsAt(String time) {
    return 'Alarme à $time';
  }

  @override
  String alarmsSkipAlarm(String time) {
    return 'Passer l\'alarme de $time';
  }

  @override
  String get alarmsNextWidget => 'Prochaine alarme';

  @override
  String get alarmsManage => 'Gérer les alarmes';

  @override
  String alarmsNextAt(String day, String time) {
    return 'Prochaine : $day à $time';
  }

  @override
  String get alarmsNoneSet => 'Aucune alarme réglée';

  @override
  String get alarmsDefaultsSection => 'Valeurs par défaut';

  @override
  String get alarmsTtsSection => 'Synthèse vocale';

  @override
  String get alarmsEditAlarm => 'Modifier l\'alarme';

  @override
  String get alarmsTime => 'Heure';

  @override
  String get alarmsRinging => 'Alarme en cours';

  @override
  String get alarmsSnoozed => 'Alarme reportée';

  @override
  String get alarmsSunriseRunning => 'Lever du soleil avant une alarme';

  @override
  String alarmsSunriseHint(String minutes) {
    return 'L\'écran s\'éclaircit pendant $minutes minutes avant la sonnerie.';
  }

  @override
  String get alarmsSunriseHintOneMinute =>
      'L\'écran s\'éclaircit pendant 1 minute avant la sonnerie.';

  @override
  String get alarmsDeleteFailed => 'Impossible de supprimer l\'alarme.';

  @override
  String alarmsDuplicate(String time) {
    return 'Une alarme est déjà réglée à $time';
  }

  @override
  String get alarmsEaseIn => 'Augmenter le volume progressivement';

  @override
  String alarmsEaseHint(String seconds) {
    return 'Atteint le volume de l\'alarme en $seconds secondes.';
  }

  @override
  String get alarmsSpeak => 'Parler pendant la sonnerie';

  @override
  String get alarmsPhrase => 'Phrase';

  @override
  String alarmsPhraseVariables(String variables) {
    return 'Variables disponibles : $variables';
  }

  @override
  String get alarmsVoiceSection => 'Alarmes vocales';

  @override
  String get alarmsVoiceManage => 'Gérer les alarmes avec Voice Satellite';

  @override
  String get alarmsVoiceHint =>
      'Nécessite le blueprint d\'alarmes de Kiosk Satellite et un agent de conversation LLM dans Home Assistant.';

  @override
  String get alarmsMusic => 'Musique';

  @override
  String get alarmsMusicNone => 'Aucune';

  @override
  String get alarmsMusicRemove => 'Retirer la musique';

  @override
  String get alarmsMusicHint =>
      'Se joue à la place de la sonnerie. Si la musique ne peut pas être lue, la sonnerie retentit.';

  @override
  String get androidAccessibilityHelp =>
      'Ferme le panneau de notifications et l\'écran des applications récentes chaque fois qu\'ils s\'ouvrent tant que le mode Kiosque ou le mode Verrouillage protège l\'écran. Kiosk Satellite ne lit aucun contenu d\'écran.';

  @override
  String get androidServiceChannelHelp =>
      'Affiché tant que le Kiosk Satellite Service maintient l\'application active lorsque l\'écran est éteint ou qu\'une autre application est au premier plan.';

  @override
  String get androidServiceListening => 'écoute d\'un mot de réveil';

  @override
  String get androidServiceRtspAudio => 'audio microphone RTSP activé';

  @override
  String get androidServiceEsphome => 'service ESPHome actif';

  @override
  String get androidServiceBluetooth => 'relais des appareils Bluetooth';

  @override
  String get androidServiceCamera => 'surveillance de la caméra';

  @override
  String get androidServiceLocation => 'signalement de la position';

  @override
  String get androidServiceRemote =>
      'service d\'administration à distance actif';

  @override
  String get androidServiceKiosk => 'protection du mode kiosque';

  @override
  String get androidServiceSessions =>
      'maintien de la connexion à Home Assistant';

  @override
  String get launcherErrorAndroidOnly =>
      'la liste des applications n\'est disponible que sous Android';

  @override
  String launcherErrorListDetail(String error) {
    return 'impossible de lister les applications : $error';
  }

  @override
  String launcherOpenFailed(String name) {
    return 'Impossible d\'ouvrir $name';
  }

  @override
  String get launcherUninstalled => 'Elle a peut-être été désinstallée.';

  @override
  String get launcherNoneHelp =>
      'Aucune pour l\'instant. Choisissez les applications que le lanceur propose.';

  @override
  String get launcherNone => 'Aucune pour l\'instant';

  @override
  String get launcherListFailed => 'Impossible de lister les applications';

  @override
  String launcherListError(String error) {
    return 'Impossible de lister les applications : $error';
  }

  @override
  String get launcherListingFailed => 'échec de la récupération de la liste';

  @override
  String get launcherEmpty =>
      'Aucune application pouvant être lancée n\'a été trouvée.';

  @override
  String get launcherSearchApps => 'Rechercher des applications';

  @override
  String get calendarTitle => 'Calendrier';

  @override
  String get calendarViewDay => 'Jour';

  @override
  String get calendarViewWeek => 'Semaine';

  @override
  String get calendarViewMonth => 'Mois';

  @override
  String get calendarViewSchedule => 'Planning';

  @override
  String get calendarToday => 'Aujourd\'hui';

  @override
  String get calendarTomorrow => 'Demain';

  @override
  String get calendarPrevious => 'Précédent';

  @override
  String get calendarNext => 'Suivant';

  @override
  String get calendarAllDay => 'Toute la journée';

  @override
  String calendarMore(String count) {
    return '+$count de plus';
  }

  @override
  String get calendarUpNext => 'À suivre';

  @override
  String calendarStartsIn(String duration) {
    return 'dans $duration';
  }

  @override
  String get calendarHappeningNow => 'Maintenant';

  @override
  String get calendarLaterToday => 'Plus tard aujourd\'hui';

  @override
  String get calendarNothingElseToday => 'Plus rien aujourd\'hui';

  @override
  String get calendarNothingPlanned => 'Rien de prévu';

  @override
  String get calendarNothingThisWeek => 'Rien de prévu cette semaine';

  @override
  String get calendarEmptyTitle => 'Aucun calendrier pour l\'instant';

  @override
  String get calendarEmptyHint =>
      'Ajoutez dans Paramètres > Calendrier les calendriers Home Assistant à afficher.';

  @override
  String calendarOffline(String time) {
    return 'Home Assistant est injoignable. Affichage des événements de $time.';
  }

  @override
  String calendarTimeRange(String start, String end) {
    return 'De $start à $end';
  }

  @override
  String calendarPeopleTwo(String first, String second) {
    return '$first et $second';
  }

  @override
  String get calendarRepeatsDaily => 'Tous les jours';

  @override
  String get calendarRepeatsWeekly => 'Toutes les semaines';

  @override
  String get calendarRepeatsMonthly => 'Tous les mois';

  @override
  String get calendarRepeatsYearly => 'Tous les ans';

  @override
  String get calendarRepeats => 'Se répète';

  @override
  String get calendarDone => 'Terminé';

  @override
  String get calendarCalendarsSection => 'Calendriers';

  @override
  String get calendarAdd => 'Ajouter un calendrier';

  @override
  String get calendarAlreadyAdded => 'Ce calendrier est déjà dans la liste.';

  @override
  String get calendarOpen => 'Ouvrir le calendrier';

  @override
  String get calendarOpenHint => 'Affiche le calendrier sur ce kiosque.';

  @override
  String get calendarEditName => 'Nom';

  @override
  String get calendarEditColor => 'Couleur';

  @override
  String get calendarEditPerson => 'Personne';

  @override
  String get calendarEditPersonHint =>
      'Affiche sa photo sur les pastilles du calendrier.';

  @override
  String get calendarEditPersonNone => 'Aucune';

  @override
  String get calendarPickCalendar => 'Choisir un calendrier';

  @override
  String get calendarPickPerson => 'Choisir une personne';

  @override
  String get calendarColorTeal => 'Bleu canard';

  @override
  String get calendarColorRust => 'Rouille';

  @override
  String get calendarColorBlue => 'Bleu';

  @override
  String get calendarColorPlum => 'Prune';

  @override
  String get calendarColorOchre => 'Ocre';

  @override
  String get calendarColorSage => 'Sauge';

  @override
  String get calendarColorRose => 'Rose';

  @override
  String get calendarColorSlate => 'Ardoise';

  @override
  String get calendarColorCustom => 'Personnalisée';

  @override
  String get calendarWidgetEvents => 'Événements affichés';

  @override
  String get calendarWidgetDays => 'Jours affichés';

  @override
  String get calendarWidgetTomorrow => 'Aujourd\'hui et demain';

  @override
  String get calendarWidgetWeek => '7 prochains jours';

  @override
  String get calendarWidgetAllDay =>
      'Afficher les événements sur toute la journée';

  @override
  String get calendarWidgetDots => 'Points de couleur';

  @override
  String get calendarWidgetDotsHint =>
      'Marque les événements avec la couleur de leur calendrier au lieu de la photo de la personne.';

  @override
  String get calendarVoiceSection => 'Calendrier vocal';

  @override
  String get calendarVoiceManage => 'Gérer le calendrier avec Voice Satellite';

  @override
  String get calendarVoiceHint =>
      'Nécessite le blueprint de calendrier de Kiosk Satellite et un agent de conversation LLM dans Home Assistant.';

  @override
  String get calendarNewEvent => 'Nouvel événement';

  @override
  String get calendarEditEvent => 'Modifier l’événement';

  @override
  String get calendarFieldTitle => 'Titre';

  @override
  String get calendarFieldTitleHint => 'Ajouter un titre';

  @override
  String get calendarFieldCalendars => 'Calendriers';

  @override
  String get calendarFieldSharedHint =>
      'S’affiche une fois, partagé entre leurs couleurs.';

  @override
  String get calendarFieldStarts => 'Début';

  @override
  String get calendarFieldEnds => 'Fin';

  @override
  String get calendarFieldStartTime => 'Heure de début';

  @override
  String get calendarFieldEndTime => 'Heure de fin';

  @override
  String get calendarFieldEndsBeforeStart => 'La fin est avant le début.';

  @override
  String get calendarFieldRepeat => 'Répéter';

  @override
  String get calendarRepeatNever => 'Ne se répète pas';

  @override
  String get calendarRepeatWeekdays => 'Tous les jours de la semaine';

  @override
  String calendarRepeatWeeklyOn(String weekday) {
    return 'Chaque semaine le $weekday';
  }

  @override
  String calendarRepeatMonthlyOn(String day) {
    return 'Chaque mois le $day';
  }

  @override
  String calendarRepeatYearlyOn(String date) {
    return 'Chaque année le $date';
  }

  @override
  String get calendarFieldLocation => 'Lieu';

  @override
  String get calendarFieldLocationHint => 'Ajouter un lieu';

  @override
  String get calendarFieldNotes => 'Notes';

  @override
  String get calendarFieldNotesHint => 'Ajouter des notes';

  @override
  String get calendarEventAdded => 'Événement ajouté';

  @override
  String get calendarEventSaved => 'Modifications enregistrées';

  @override
  String get calendarEventDeleted => 'Événement supprimé';

  @override
  String get calendarSaveFailed => 'Impossible d’enregistrer l’événement';

  @override
  String get calendarDeleteFailed => 'Impossible de supprimer l’événement';

  @override
  String calendarEditReadOnly(String calendar) {
    return '$calendar est en lecture seule.';
  }

  @override
  String calendarEditGone(String calendar) {
    return 'L’événement n’est plus dans $calendar.';
  }

  @override
  String calendarEditNotAllowed(String calendar) {
    return 'L’utilisateur Home Assistant du kiosque ne peut pas modifier $calendar.';
  }

  @override
  String calendarDeleteTitle(String title) {
    return 'Supprimer $title ?';
  }

  @override
  String calendarDeleteShared(String names) {
    return 'Il est retiré de tous les calendriers où il figure : $names.';
  }

  @override
  String calendarSaveRepeatTitle(String title) {
    return 'Enregistrer les modifications de $title ?';
  }

  @override
  String get calendarSaveRepeatFollowing =>
      'La nouvelle répétition commence ce jour-là.';

  @override
  String get calendarScopeThis => 'Cet événement';

  @override
  String get calendarScopeFollowing => 'Cet événement et les suivants';

  @override
  String get calendarScopeAll => 'Tous les événements';

  @override
  String get calendarEditingSection => 'Modification';

  @override
  String calendarUpNextFor(String name) {
    return 'À suivre pour $name';
  }

  @override
  String get cameraViewerConnecting => 'Connexion...';

  @override
  String get cameraViewerReconnecting => 'Reconnexion...';

  @override
  String cameraViewerTrying(String transport) {
    return 'Tentative via $transport...';
  }

  @override
  String cameraViewerCannotDecode(String codec) {
    return 'Cet appareil ne peut pas décoder le $codec';
  }

  @override
  String get cameraViewerCannotDecodeStream =>
      'Cet appareil ne peut pas décoder ce flux';

  @override
  String cameraViewerHaRetry(String seconds) {
    return 'Impossible de joindre Home Assistant. Nouvel essai dans $seconds s';
  }

  @override
  String cameraViewerServerRetry(String seconds) {
    return 'Impossible de joindre le serveur de caméra. Nouvel essai dans $seconds s';
  }

  @override
  String cameraViewerConnectionRetry(String seconds) {
    return 'Échec de la connexion. Nouvel essai dans $seconds s';
  }

  @override
  String cameraViewerStartDelayedRetry(String seconds) {
    return 'Le serveur de caméra n\'a pas pu démarrer ce flux. Nouvel essai dans $seconds s';
  }

  @override
  String cameraViewerMissingRetry(String seconds) {
    return 'Flux introuvable sur le serveur de caméra. Nouvel essai dans $seconds s';
  }

  @override
  String cameraViewerLoginRetry(String seconds) {
    return 'Le serveur de caméra a rejeté l\'authentification. Nouvel essai dans $seconds s';
  }

  @override
  String get cameraViewerDoubleTapHint => 'Touchez deux fois pour fermer';

  @override
  String get commonImport => 'Importer';

  @override
  String get commonBack => 'Retour';

  @override
  String get commonNext => 'Suivant';

  @override
  String get commonFinish => 'Terminer';

  @override
  String get commonWorking => 'Traitement en cours…';

  @override
  String get commonSettings => 'Paramètres';

  @override
  String get commonCancel => 'Annuler';

  @override
  String get commonOk => 'OK';

  @override
  String get commonGrant => 'Autoriser';

  @override
  String get commonEnable => 'Activer';

  @override
  String get commonRefresh => 'Actualiser';

  @override
  String get commonTest => 'Tester';

  @override
  String get commonInstall => 'Installer';

  @override
  String get commonSave => 'Enregistrer';

  @override
  String get commonRetry => 'Réessayer';

  @override
  String get commonCopy => 'Copier';

  @override
  String get commonAdd => 'Ajouter';

  @override
  String get commonRemove => 'Retirer';

  @override
  String get commonClose => 'Fermer';

  @override
  String get commonClear => 'Effacer';

  @override
  String get commonBrowse => 'Parcourir';

  @override
  String get commonSet => 'Définir';

  @override
  String get commonHour => 'Heure';

  @override
  String get commonMinute => 'Minute';

  @override
  String get commonUp => 'Haut';

  @override
  String get commonDown => 'Bas';

  @override
  String get commonDelete => 'Supprimer';

  @override
  String get commonSaveFailed => 'Échec de l\'enregistrement';

  @override
  String get commonColorWhite => 'Blanc';

  @override
  String get commonColorWarm => 'Chaud';

  @override
  String get commonColorRecent => 'Récentes';

  @override
  String get commonColorOpacity => 'Opacité';

  @override
  String get commonColorAmber => 'Ambre';

  @override
  String get commonColorRed => 'Rouge';

  @override
  String get commonColorGreen => 'Vert';

  @override
  String get commonColorBlue => 'Bleu';

  @override
  String get commonColorCyan => 'Cyan';

  @override
  String get commonColorDim => 'Tamisé';

  @override
  String get commonEdit => 'Modifier';

  @override
  String get commonMoveUp => 'Monter';

  @override
  String get commonMoveDown => 'Descendre';

  @override
  String get commonPreviousMonth => 'Mois précédent';

  @override
  String get commonNextMonth => 'Mois suivant';

  @override
  String get commonLoading => 'Chargement…';

  @override
  String get commonChoose => 'Choisir';

  @override
  String get dlnaPortInvalid =>
      'Saisissez un port entre 1024 et 65535, ou laissez ce champ vide';

  @override
  String get commonSelectAll => 'Tout sélectionner';

  @override
  String get dashboardPickerSearch => 'Rechercher des vues';

  @override
  String get dashboardPickerSearchAll =>
      'Rechercher des tableaux de bord et des vues';

  @override
  String get dashboardPickerCurrent => 'Actuelle';

  @override
  String get dashboardPickerDashboards => 'Tableaux de bord';

  @override
  String get dashboardPickerSubviews => 'Sous-vues';

  @override
  String get dashboardPickerSubview => 'Sous-vue';

  @override
  String get dashboardPickerWhole => 'Tableau de bord entier';

  @override
  String get dashboardPickerBuildsOwn => 'Génère ses propres vues';

  @override
  String get dashboardPickerIngressPage => 'Page Ingress';

  @override
  String get dashboardPickerBuiltInPage => 'Page Home Assistant';

  @override
  String get dashboardPickerNativeGroup => 'Tableaux de bord natifs';

  @override
  String get dashboardPickerHaGroup => 'Tableaux de bord HA';

  @override
  String get dashboardPickerIngressGroup => 'Pages Ingress';

  @override
  String get dashboardPickerBuiltInGroup => 'Pages HA';

  @override
  String get dashboardPickerWholeHelp =>
      'Ce tableau de bord génère ses propres vues, le kiosque l\'ouvre donc en entier.';

  @override
  String dashboardPickerViewCount(String count) {
    return '$count vues';
  }

  @override
  String get dashboardPickerOneView => '1 vue';

  @override
  String get dashboardPickerOffline => 'Impossible de joindre Home Assistant';

  @override
  String get dashboardPickerOfflineHelp =>
      'Les tableaux de bord se chargeront dès le retour de la connexion.';

  @override
  String get dashboardPickerTryAgain => 'Réessayer';

  @override
  String get dashboardPickerEmpty => 'Aucun tableau de bord pour l\'instant';

  @override
  String get dashboardPickerEmptyHelp =>
      'Les tableaux de bord ajoutés dans Home Assistant apparaissent ici.';

  @override
  String get dashboardPickerNoMatch => 'Aucune vue ne correspond';

  @override
  String dashboardPickerSelected(String count) {
    return '$count sélectionnées';
  }

  @override
  String get dashboardPickerDone => 'Terminé';

  @override
  String get dashboardPickerShowing => 'Affichée';

  @override
  String get dashboardPickerMissing =>
      'Cette vue n\'existe plus dans Home Assistant. Choisissez-en une autre.';

  @override
  String get dashboardPickerAddViews => 'Ajouter des vues';

  @override
  String get dashboardPickerDefault => 'Tableau de bord par défaut';

  @override
  String get dashboardPickerDefaultHelp =>
      'La vue que le kiosque affiche à son démarrage.';

  @override
  String get dashboardPickerOnePage => '1 page';

  @override
  String dashboardPickerPageCount(String count) {
    return '$count pages';
  }

  @override
  String get dlnaCannotDecode =>
      'Cet appareil ne peut pas décoder cette vidéo.';

  @override
  String get dlnaCannotRead => 'Ce fichier n\'a pas pu être lu.';

  @override
  String get dlnaCannotPlay => 'Ce média n\'a pas pu être lu.';

  @override
  String get dlnaSeeLogs =>
      'Consultez les journaux de l\'application pour plus de détails';

  @override
  String get dlnaLoading => 'Chargement du média';

  @override
  String get dlnaImageFailed => 'Cette image n\'a pas pu être affichée.';

  @override
  String get dlnaStop => 'Arrêter la lecture';

  @override
  String drawerPluginAction(String pluginName, String actionTitle) {
    return '$pluginName : $actionTitle';
  }

  @override
  String get drawerPluginActionErrorTitle => 'Action du plugin';

  @override
  String get drawerPluginActionError => 'Impossible d\'exécuter cette action.';

  @override
  String get drawerDashboard => 'Tableau de bord';

  @override
  String get drawerHaKiosk => 'Mode kiosque HA';

  @override
  String get drawerCameraView => 'Vue caméra';

  @override
  String get drawerIntercom => 'Interphone';

  @override
  String get drawerMusicAssistant => 'Music Assistant';

  @override
  String get drawerHidePlayer => 'Masquer le lecteur flottant';

  @override
  String get drawerShowPlayer => 'Afficher le lecteur flottant';

  @override
  String get drawerNowPlaying => 'Lecture en cours';

  @override
  String get drawerScreensaver => 'Démarrer l\'économiseur d\'écran';

  @override
  String get drawerLockdown => 'Mode verrouillage';

  @override
  String get drawerHoldOff => 'Désactiver le mode maintien';

  @override
  String get drawerHoldOn => 'Activer le mode maintien';

  @override
  String get drawerApps => 'Applications';

  @override
  String get drawerClearCache => 'Vider le cache web';

  @override
  String get drawerRestartDevice => 'Redémarrer l\'appareil';

  @override
  String get drawerRestartConfirm =>
      'Redémarrer cet appareil ? Kiosk Satellite revient automatiquement au démarrage.';

  @override
  String get drawerRestart => 'Redémarrer';

  @override
  String get drawerExitApplication => 'Quitter l\'application';

  @override
  String get drawerExitConfirm => 'Fermer Kiosk Satellite ?';

  @override
  String get drawerExit => 'Quitter';

  @override
  String get drawerHoldActive => 'Le mode maintien est activé';

  @override
  String get drawerHoldHelp =>
      'L\'économiseur d\'écran et les minuteries sont en pause · appuyez pour désactiver';

  @override
  String get drawerThemeDark => 'Sombre';

  @override
  String get drawerThemeLight => 'Clair';

  @override
  String get drawerThemeAndroid => 'Suivre Android';

  @override
  String get drawerItemsSearch => 'Rechercher des éléments du menu';

  @override
  String get drawerItemsSettingsKept =>
      'Toujours affiché tant que l\'administration à distance est désactivée.';

  @override
  String drawerVersion(String version) {
    return 'Version $version';
  }

  @override
  String get drawerUpdateAvailable => 'Mise à jour disponible';

  @override
  String drawerUpdateInstall(String version) {
    return 'Version $version · appuyez pour installer';
  }

  @override
  String get drawerUpdateChecking => 'Vérification des mises à jour…';

  @override
  String get drawerUpdateCurrent => 'À jour';

  @override
  String get drawerUpdateCurrentHelp => 'Vous êtes sur la dernière version.';

  @override
  String get drawerUpdateCheckFailed =>
      'Échec de la vérification des mises à jour';

  @override
  String get drawerUpdateOffline => 'L\'appareil est-il en ligne ?';

  @override
  String drawerUpdateTo(String version) {
    return 'Mettre à jour vers $version';
  }

  @override
  String get drawerUpdateInstructions =>
      'Le téléchargement démarre quand vous appuyez sur Mettre à jour. Android vous demande de confirmer l\'installation.';

  @override
  String get drawerUpdateRelaunch =>
      'Sans l\'autorisation « Affichage par-dessus d\'autres applications », l\'application ne peut pas se rouvrir après une mise à jour.';

  @override
  String get drawerUpdate => 'Mettre à jour';

  @override
  String get drawerUpdateDownloading => 'Téléchargement de la mise à jour';

  @override
  String get drawerUpdateStarting => 'Démarrage…';

  @override
  String get drawerUpdateFailed => 'Échec de la mise à jour';

  @override
  String get drawerUpdates => 'Mises à jour';

  @override
  String get drawerNoReleaseNotes => 'Aucune note de version.';

  @override
  String get entityPickerNoArea => 'Aucune pièce';

  @override
  String get entityPickerAll => 'Tous';

  @override
  String get entityPickerChoose => 'Choisir une entité';

  @override
  String get entityPickerNoMatch => 'Aucun résultat';

  @override
  String get entityPickerOfflineHelp =>
      'Les entités se chargeront au retour de la connexion.';

  @override
  String get entityPickerMissing =>
      'Cette entité n\'existe plus dans Home Assistant. Choisissez-en une autre.';

  @override
  String get entityPickerOrderHint =>
      'Faites glisser ou utilisez les flèches pour changer l\'ordre.';

  @override
  String get entityPickerFull => 'Retirez-en une pour en ajouter une autre.';

  @override
  String get entityPickerAdd => 'Ajouter des entités';

  @override
  String entityPickerShowing(String count, String max) {
    return '$count sur $max affichées';
  }

  @override
  String get esphomeAllExposed =>
      'Toutes les entités disponibles sont exposées';

  @override
  String esphomeExcludedCount(String count) {
    return '$count exclues';
  }

  @override
  String get esphomeEntitySearch => 'Rechercher des entités';

  @override
  String get esphomeEntityLoading => 'Chargement des entités…';

  @override
  String get esphomeEntityUnavailable => 'Actuellement indisponible';

  @override
  String get esphomeEntityNoMatch => 'Aucune entité correspondante';

  @override
  String get esphomeEntityLoadFailed =>
      'Impossible de charger les entités. Fermez le sélecteur et réessayez.';

  @override
  String get esphomeEntitySaveFailed =>
      'Impossible d\'enregistrer les exclusions. Réessayez.';

  @override
  String get esphomeTypeConfig => 'Configuration';

  @override
  String get esphomeTypeDiagnostics => 'Diagnostics';

  @override
  String get esphomeTypeSensorGroup => 'Capteur';

  @override
  String get esphomeTypeControl => 'Contrôle';

  @override
  String get esphomeTypeSensor => 'capteur';

  @override
  String get esphomeTypeTextSensor => 'capteur de texte';

  @override
  String get esphomeTypeBinarySensor => 'capteur binaire';

  @override
  String get esphomeTypeCamera => 'caméra';

  @override
  String get esphomeTypeSwitch => 'interrupteur';

  @override
  String get esphomeTypeButton => 'bouton';

  @override
  String get esphomeTypeNumber => 'nombre';

  @override
  String get esphomeTypeSelect => 'sélecteur';

  @override
  String get esphomeTypeLight => 'lumière';

  @override
  String get esphomeTypeUpdate => 'mise à jour';

  @override
  String get esphomeTypeText => 'texte';

  @override
  String faceEnrollTitle(String name) {
    return 'Enregistrement de $name';
  }

  @override
  String faceEnrollStepOf(String step, String total) {
    return 'Étape $step sur $total';
  }

  @override
  String get faceEnrollStepLook => 'Regardez l\'écran';

  @override
  String get faceEnrollStepSideA => 'Tournez un peu la tête d\'un côté';

  @override
  String get faceEnrollStepSideB => 'Maintenant un peu de l\'autre côté';

  @override
  String get faceEnrollStepFar => 'Reculez d\'un pas';

  @override
  String get faceEnrollHintNoFace => 'Aucun visage visible';

  @override
  String get faceEnrollHintSeveral => 'Une seule personne devrait être visible';

  @override
  String get faceEnrollHintCloser => 'Approchez-vous un peu';

  @override
  String get faceEnrollHintFarther => 'Reculez encore un peu';

  @override
  String get faceEnrollHintTurnMore => 'Tournez un peu plus';

  @override
  String get faceEnrollHintTurnLess => 'Tournez un peu moins';

  @override
  String get faceEnrollHintOtherSide => 'Maintenant de l\'autre côté';

  @override
  String get faceEnrollHintDark => 'Trop sombre pour voir votre visage';

  @override
  String get faceEnrollHintOtherFace => 'C\'est un autre visage';

  @override
  String faceEnrollSaved(String name) {
    return 'Visage enregistré pour $name';
  }

  @override
  String get faceEnrollSavedPartly =>
      'Une partie du visage a été enregistrée. Recommencez l\'enregistrement pour terminer.';

  @override
  String get faceEnrollTooShort =>
      'Le visage n\'a pas été vu assez longtemps. Rien n\'a été sauvegardé.';

  @override
  String get faceEnrollUnavailable =>
      'La reconnaissance faciale nécessite Ground Control avec Vision Match et la reconnaissance faciale activés.';

  @override
  String get faceEnrollLost =>
      'La connexion à Ground Control a été perdue. Rien n\'a été sauvegardé.';

  @override
  String get filesUpload => 'Envoyer un fichier';

  @override
  String get filesUploading => 'Envoi…';

  @override
  String get filesUploadFailed => 'Échec de l\'envoi';

  @override
  String get filesUploaded => 'Envoyé';

  @override
  String filesUploadingProgress(String current, String total) {
    return 'Envoi $current sur $total…';
  }

  @override
  String filesUploadedCount(String count) {
    return '$count fichiers envoyés';
  }

  @override
  String get filesPermissionMissing =>
      'Autorisation « Accès à tous les fichiers » manquante';

  @override
  String get filesPermissionHelp =>
      'Sans elle, seul le dossier de l\'application peut être parcouru. L\'écran d\'autorisation s\'ouvre sur la tablette.';

  @override
  String get filesGrant => 'Autoriser sur l\'appareil';

  @override
  String get filesUp => 'Remonter d\'un dossier';

  @override
  String get filesShared => 'Stockage partagé';

  @override
  String get filesApp => 'Dossier de l\'application';

  @override
  String get filesReadFailed => 'Impossible de lire le dossier';

  @override
  String get filesEmpty => 'Dossier vide';

  @override
  String get filesEmptyHelp => 'Rien ici pour l\'instant.';

  @override
  String get filesFolder => 'Dossier';

  @override
  String get filesDownload => 'Télécharger';

  @override
  String get filesDownloadFailed => 'Échec du téléchargement';

  @override
  String filesDeleteTitle(String name) {
    return 'Supprimer $name ?';
  }

  @override
  String get filesDeleteHelp => 'Le fichier est retiré de l\'appareil.';

  @override
  String get filesInvalidPath => 'Chemin invalide';

  @override
  String get filesNoFolder => 'Ce dossier n\'existe pas';

  @override
  String get filesNoFile => 'Ce fichier n\'existe pas';

  @override
  String filesReadError(String error) {
    return 'Impossible de lire le dossier : $error';
  }

  @override
  String filesWriteError(String error) {
    return 'Échec de l\'écriture : $error';
  }

  @override
  String get filesDeleteFailed => 'Impossible de supprimer le fichier';

  @override
  String get fleetFleetManagementNeedsTheRemoteAdmin =>
      'La gestion de flotte nécessite l\'administration à distance';

  @override
  String get fleetKiosksFindEachOtherThroughItTurnOnRemote =>
      'Les kiosques se trouvent entre eux grâce à elle. Activez Gestion à distance et Trouver d\'autres kiosques dans Appareil, puis revenez ici.';

  @override
  String get fleetLeadThisFleet => 'Diriger cette flotte';

  @override
  String get fleetSyncThisKioskSSettingsToItsFollowersRequires =>
      'Synchroniser les paramètres de ce kiosque avec ses suiveurs. Nécessite que tous les kiosques exécutent la même version.';

  @override
  String get fleetAKioskThatFollowsALeaderCannotLead =>
      'Un kiosque qui suit un leader ne peut pas diriger.';

  @override
  String get fleetFollowers => 'Suiveurs';

  @override
  String get fleetProfiles => 'Profils';

  @override
  String get fleetLeader => 'Leader';

  @override
  String get fleetLearnWhichSettingsSyncAndWhichDoNotIn =>
      'Découvrez quels paramètres se synchronisent et lesquels ne le font pas dans la ';

  @override
  String get fleetFleetManagementDocumentation =>
      'documentation de la gestion de flotte';

  @override
  String get fleetMore => 'Plus';

  @override
  String get fleetSearchFollowers =>
      'Les kiosques que celui-ci dirige, leur état et un moyen d\'en ajouter un.';

  @override
  String get fleetAddAKiosk => 'Ajouter un kiosque';

  @override
  String get fleetAddAKioskFollowerAcceptsOnScreenOrRemoteAdmin =>
      'Ajoutez un kiosque détecté ou saisissez son adresse IP. Le suiveur accepte l\'invitation sur son écran ou dans son administration à distance.';

  @override
  String get fleetSendInvitation => 'Envoyer l\'invitation';

  @override
  String get fleetInviteAgain => 'Inviter à nouveau';

  @override
  String fleetRemoveName(String name) {
    return 'Retirer $name ?';
  }

  @override
  String get fleetItStopsFollowingThisKioskAndKeepsItsSettings =>
      'Il arrête de suivre ce kiosque et conserve ses paramètres.';

  @override
  String fleetNameWantsToLeadThisKiosk(String name) {
    return '$name souhaite diriger ce kiosque';
  }

  @override
  String get fleetItsSettingsReplaceThisKioskSInTheCategories =>
      'Ses paramètres remplacent ceux de ce kiosque dans les catégories qu\'il synchronise, à partir de maintenant. Ce kiosque conserve son nom et son identité.';

  @override
  String get fleetItsSettingsReplaceThisKioskSInTheCategoriesDetail =>
      'Ses paramètres remplacent ceux de ce kiosque dans les catégories qu\'il synchronise, à partir de maintenant. Ce kiosque conserve son nom, ses identités Home Assistant, Music Assistant et ESPHome ainsi que ses choix matériels. Vous pouvez quitter la flotte à tout moment dans Paramètres, Gestion de flotte.';

  @override
  String get fleetAccept => 'Accepter';

  @override
  String get fleetLookingForOtherKiosks => 'Recherche d\'autres kiosques…';

  @override
  String get fleetNoOtherKioskFoundOnThisNetworkAKiosk =>
      'Aucun kiosque détecté. Utilisez Ajouter par IP pour en trouver un à une adresse connue.';

  @override
  String fleetFollowsName(String name) {
    return 'Suit $name';
  }

  @override
  String get fleetLeadsAFleet => 'Dirige une flotte';

  @override
  String get fleetNoFleetManagement => 'Pas de gestion de flotte';

  @override
  String get fleetKiosksOnThisNetworkThatDoNotFollowThis =>
      'Kiosques de ce réseau qui ne suivent pas celui-ci. Choisissez-en un et définissez ce qu\'il recevra pour lui envoyer l\'invitation. Si sa version n\'inclut pas la gestion de flotte, il pourra rejoindre la flotte lorsqu\'il sera mis à jour.';

  @override
  String get fleetJoinedTheFleet => 'A rejoint la flotte';

  @override
  String get fleetSettingsFromTheLeaderArriveShortly =>
      'Les paramètres du leader arrivent sous peu.';

  @override
  String get fleetAddByIp => 'Ajouter par IP';

  @override
  String get fleetFindKiosk => 'Trouver le kiosque';

  @override
  String get fleetFindingKiosk => 'Recherche du kiosque…';

  @override
  String get fleetIpAddress => 'Adresse IP';

  @override
  String get fleetRemoteAdminPort => 'Port de l\'administration à distance';

  @override
  String get fleetAddressHelp =>
      'Saisissez l\'adresse IP du kiosque et le port de l\'administration à distance.';

  @override
  String get fleetAddAProfile => 'Ajouter un profil';

  @override
  String get fleetTheCollectionOfSettingsCredentialsAndExclusionsToSync =>
      'L\'ensemble des paramètres, identifiants et exclusions à synchroniser.';

  @override
  String get fleetNewProfile => 'Nouveau profil';

  @override
  String get fleetProfile => 'Profil';

  @override
  String get fleetUpdatesOnly => 'Mises à jour uniquement';

  @override
  String get fleetNothingSyncsOnlyUpdatesArePushed =>
      'Rien ne se synchronise. Seules les mises à jour sont envoyées.';

  @override
  String
  fleetCategoriesSelectedOfTotalCredentialsCredentialsOfCredentialtotalExcluded(
    String selected,
    String total,
    String credentials,
    String credentialTotal,
    String excluded,
  ) {
    return 'Catégories : $selected sur $total. Identifiants : $credentials sur $credentialTotal. Exclus : $excluded.';
  }

  @override
  String get fleetThisProfileIsGone => 'Ce profil n\'existe plus';

  @override
  String get fleetItWasDeletedFromAnotherPage =>
      'Il a été supprimé depuis une autre page.';

  @override
  String get fleetName => 'Nom';

  @override
  String get fleetRename => 'Renommer';

  @override
  String get fleetRenameProfile => 'Renommer le profil';

  @override
  String get fleetWhatItSyncs => 'Ce qu\'il synchronise';

  @override
  String get fleetNothing => 'Rien';

  @override
  String get fleetKiosksOnThisProfileKeepEverySettingOfTheir =>
      'Les kiosques sur ce profil conservent tous leurs propres paramètres. Le leader se contente de leur envoyer les mises à jour.';

  @override
  String get fleetCategories => 'Catégories';

  @override
  String fleetSelectedOfTotalNames(
    String selected,
    String total,
    String names,
  ) {
    return '$selected sur $total : $names';
  }

  @override
  String get fleetCredentials => 'Identifiants';

  @override
  String get fleetNoneTravel => 'Aucun identifiant synchronisé';

  @override
  String get fleetIncludeTheDashboard => 'Inclure le tableau de bord';

  @override
  String get fleetTheStartPageAndTheDefaultDashboard =>
      'La page de démarrage et le tableau de bord par défaut.';

  @override
  String get fleetExcludedSettings => 'Paramètres exclus';

  @override
  String get fleetOneSettingLeftOut => 'Un paramètre exclu';

  @override
  String fleetCountSettingsLeftOut(String count) {
    return '$count paramètres exclus';
  }

  @override
  String get fleetNoKiosksAssigned => 'Aucun kiosque assigné';

  @override
  String get fleetAssignThisProfileToAKioskOnTheFleet =>
      'Assignez ce profil à un kiosque sur la page Gestion de flotte.';

  @override
  String get fleetDuplicate => 'Dupliquer';

  @override
  String get fleetCloneThisProfileIntoANewOne =>
      'Cloner ce profil dans un nouveau.';

  @override
  String get fleetDuplicateProfile => 'Dupliquer le profil';

  @override
  String fleetNameCopy(String name) {
    return 'Copie de $name';
  }

  @override
  String get fleetDeleteProfile => 'Supprimer le profil';

  @override
  String get fleetNoKioskIsOnIt => 'Aucun kiosque ne l\'utilise.';

  @override
  String get fleetKiosksOnItGetTheDefaultProfile =>
      'Les kiosques qui l\'utilisent reçoivent le profil par défaut.';

  @override
  String fleetDeleteName(String name) {
    return 'Supprimer $name ?';
  }

  @override
  String get fleetBlackScreens => 'Écrans noirs';

  @override
  String fleetSyncToName(String name) {
    return 'Synchroniser avec $name';
  }

  @override
  String get fleetDefault => 'Par défaut';

  @override
  String get fleetNone => 'Aucun';

  @override
  String get fleetSearchProfiles =>
      'Les listes nommées qu\'un suiveur peut recevoir : catégories, identifiants, le tableau de bord et les paramètres exclus.';

  @override
  String get fleetIncludeNativeDashboards =>
      'Inclure les tableaux de bord natifs';

  @override
  String get fleetIncludeNativeDashboardsHint =>
      'Les kiosques de ce profil partagent tous les tableaux de bord natifs. Le leader conserve la copie de référence.';

  @override
  String get fleetSyncNow => 'Synchroniser maintenant';

  @override
  String get fleetChangedHereWaitingForTheLeader =>
      'Modifié ici, en attente du leader';

  @override
  String fleetSyncedTime(String time) {
    return 'Synchronisé $time';
  }

  @override
  String get fleetWaitingForTheFirstSync =>
      'En attente de la première synchronisation';

  @override
  String get fleetNothingYet => 'Rien pour l\'instant';

  @override
  String get fleetNoCredentials => 'Aucun identifiant';

  @override
  String fleetWithTheNames(String names) {
    return 'Avec $names';
  }

  @override
  String get fleetTheDashboard => 'le tableau de bord';

  @override
  String get fleetNoDashboard => 'aucun tableau de bord';

  @override
  String get fleetTheDashboardDetail => 'Le tableau de bord';

  @override
  String get fleetNoDashboardDetail => 'Aucun tableau de bord';

  @override
  String get fleetSyncedFromTheLeader => 'Synchronisé depuis le leader';

  @override
  String get fleetLeaveTheFleet => 'Quitter la flotte';

  @override
  String get fleetStopsTheSyncSettingsStayAsTheyAre =>
      'Arrête la synchronisation. Les paramètres restent tels quels.';

  @override
  String get fleetLeaveTheFleetDetail => 'Quitter la flotte ?';

  @override
  String fleetNameStopsPushingSettingsHereEverythingStaysAsIt(String name) {
    return '$name cesse d\'envoyer des paramètres ici. Tout reste tel quel pour l\'instant.';
  }

  @override
  String get fleetLeave => 'Quitter';

  @override
  String get fleetJustNow => 'à l\'instant';

  @override
  String fleetCountMinAgo(String count) {
    return 'il y a $count min';
  }

  @override
  String fleetCountHAgo(String count) {
    return 'il y a $count h';
  }

  @override
  String fleetCountDaysAgo(String count) {
    return 'il y a $count jours';
  }

  @override
  String fleetNameLeadsTheseSettingsAChangeHereIsReplaced(String name) {
    return '$name dirige ces paramètres. Un changement ici est remplacé à la prochaine synchronisation.';
  }

  @override
  String get fleetDeclinedOnTheKiosk => 'Refusé sur le kiosque';

  @override
  String get fleetWaitingForItsOk => 'En attente de son accord';

  @override
  String get fleetLeftTheFleet => 'A quitté la flotte';

  @override
  String fleetSendingPercent(String percent) {
    return 'Envoi $percent %';
  }

  @override
  String get fleetInstalling => 'Installation';

  @override
  String fleetRunsVersionThisKioskNeedsAnUpdate(String version) {
    return 'Exécute $version, ce kiosque a besoin d\'une mise à jour';
  }

  @override
  String fleetNeedsVersion(String version) {
    return 'Nécessite $version';
  }

  @override
  String fleetDownloadingPercent(String percent) {
    return 'Téléchargement $percent %';
  }

  @override
  String get fleetSyncing => 'Synchronisation…';

  @override
  String get fleetErrorUnreachable => 'Injoignable';

  @override
  String get fleetErrorBadAnswer => 'Réponse invalide';

  @override
  String get fleetErrorThePushFailed => 'L\'envoi a échoué';

  @override
  String get fleetErrorLeadThisFleetIsOff =>
      'Diriger cette flotte est désactivé';

  @override
  String get fleetErrorTheRemoteAdminAndFindOtherKiosksMustBeOn =>
      'L\'administration à distance et Trouver d\'autres kiosques doivent être activés';

  @override
  String get fleetErrorPickAnotherKiosk => 'Choisissez un autre kiosque';

  @override
  String get fleetErrorThatKioskIsNotOnTheNetworkRightNow =>
      'Ce kiosque n\'est pas sur le réseau actuellement';

  @override
  String get fleetErrorThatKioskDidNotAnswer => 'Ce kiosque n\'a pas répondu';

  @override
  String get fleetErrorThatKioskRefusedTheInvitation =>
      'Ce kiosque a refusé l\'invitation';

  @override
  String get fleetErrorTheDefaultProfileStays =>
      'Le profil Par défaut est conservé';

  @override
  String get fleetErrorTheUpdatesOnlyProfileStays =>
      'Le profil Mises à jour uniquement est conservé';

  @override
  String get fleetErrorNoSuchProfile => 'Ce profil n\'existe pas';

  @override
  String get fleetErrorNoSuchFollower => 'Ce suiveur n\'existe pas';

  @override
  String get fleetErrorNoInvitationIsWaiting => 'Aucune invitation en attente';

  @override
  String get fleetErrorMalformedInvitation => 'Invitation malformée';

  @override
  String get fleetErrorCouldNotMintAToken => 'Impossible de générer un jeton';

  @override
  String get fleetErrorNotAFollowerYet => 'pas encore un suiveur';

  @override
  String get fleetErrorOffline => 'hors ligne';

  @override
  String get fleetErrorUpToDate => 'à jour';

  @override
  String get fleetErrorAlreadyDownloading => 'téléchargement déjà en cours';

  @override
  String get fleetErrorDidNotAnswer => 'n\'a pas répondu';

  @override
  String get fleetErrorDidNotTakeTheUpload => 'n\'a pas accepté l\'envoi';

  @override
  String fleetProfileNameExists(String name) {
    return 'Un profil nommé $name existe déjà';
  }

  @override
  String fleetAlreadyOnVersion(String version) {
    return 'déjà en version $version';
  }

  @override
  String get fleetUnsupportedBuild =>
      'Ce kiosque utilise une version sans gestion de flotte. Il pourra rejoindre la flotte lorsqu\'il sera mis à jour.';

  @override
  String get fleetErrorAddressMismatch =>
      'Cette adresse appartient à un autre kiosque ou à une autre flotte';

  @override
  String get fleetErrorInvalidIp => 'Saisissez une adresse IP valide.';

  @override
  String get fleetErrorInvalidPort => 'Saisissez un port entre 1 et 65535.';

  @override
  String get fleetErrorIdentityNotReady =>
      'L\'identité de ce kiosque n\'est pas encore prête. Réessayez.';

  @override
  String get fleetErrorInvalidIdentity =>
      'Cette adresse n\'a pas renvoyé d\'identité de kiosque valide.';

  @override
  String get fleetErrorAlreadyMember =>
      'Ce kiosque appartient déjà à cette flotte.';

  @override
  String get fleetErrorIsLeader => 'Ce kiosque dirige une flotte.';

  @override
  String get fleetErrorOtherLeader => 'Ce kiosque suit déjà un autre leader.';

  @override
  String fleetPluginsNames(String names) {
    return 'Plugins : $names';
  }

  @override
  String fleetCouldNotInstallNameReason(String name, String reason) {
    return 'Impossible d\'installer $name : $reason';
  }

  @override
  String fleetReinstallNameOnThisKioskToSyncIt(String name) {
    return 'Réinstallez $name sur ce kiosque pour le synchroniser';
  }

  @override
  String get fleetSwitchKiosk => 'Changer de kiosque';

  @override
  String get fleetKiosksOnThisNetworkWithTheRemoteAdminOn =>
      'Kiosques détectés et membres de flotte enregistrés. En choisir un ouvre son administration à distance ici, sur cette même page.';

  @override
  String get fleetNoOtherKioskFoundOnThisNetworkAKioskDetail =>
      'Aucun autre kiosque trouvé. Les kiosques apparaissent via la découverte réseau ou l\'appartenance enregistrée à une flotte.';

  @override
  String get fleetSyncedCredentials => 'Identifiants synchronisés';

  @override
  String get fleetTheSettingsOnThisListWillNotBeSynced =>
      'Les paramètres de cette liste ne seront pas synchronisés avec les suiveurs.';

  @override
  String get fleetNothingLeftOut => 'Rien n\'est exclu';

  @override
  String get fleetSyncItAgain => 'Le resynchroniser';

  @override
  String get fleetAddASetting => 'Ajouter un paramètre';

  @override
  String get fleetExcludeASetting => 'Exclure un paramètre';

  @override
  String get fleetSearchSettings => 'Rechercher des paramètres';

  @override
  String fleetCountMoreTypeToNarrowTheList(String count) {
    return '$count de plus. Tapez pour affiner la liste.';
  }

  @override
  String fleetNotSyncedNote(String note) {
    return 'Non synchronisé : $note';
  }

  @override
  String get fleetTheAssignedSatellite => 'le satellite assigné';

  @override
  String get fleetMicrophoneAndSpeakerDevicesMicGain =>
      'périphériques microphone et haut-parleur, gain du micro';

  @override
  String get fleetTheDeviceCamera => 'la caméra de l\'appareil';

  @override
  String get fleetTheFollowedPlayerTheSendspinPlayerId =>
      'le lecteur suivi, l\'identifiant du lecteur Sendspin';

  @override
  String get fleetNodeNameMacEncryptionKey =>
      'nom du nœud, MAC, clé de chiffrement';

  @override
  String get fleetThePinIsAlsoSynced => 'le code PIN est également synchronisé';

  @override
  String get fleetTheKeyUnlessSyncedAsACredential =>
      'la clé, sauf si synchronisée comme identifiant';

  @override
  String get fleetTheAlarmsThemselves => 'les alarmes elles-mêmes';

  @override
  String get fleetNameRemoteAdministrationRendererWorkaroundsScale =>
      'nom, administration à distance, contournements de rendu, échelle';

  @override
  String get fleetHomeAssistantToken => 'Jeton Home Assistant';

  @override
  String get fleetMusicAssistantToken => 'Jeton Music Assistant';

  @override
  String get fleetImmichApiKey => 'Clé API Immich';

  @override
  String get fleetOpenAiApiKey => 'Clé API OpenAI';

  @override
  String get fleetXaiApiKey => 'Clé API xAI';

  @override
  String get fleetGeminiApiKey => 'Clé API Gemini';

  @override
  String get fleetVercelApiKey => 'Clé API Vercel AI Gateway';

  @override
  String get fleetMcpServerToken => 'Jeton du serveur MCP';

  @override
  String get fleetPlugins => 'Plugins';

  @override
  String get fleetPluginSecrets => 'Secrets des plugins';

  @override
  String get fleetNoPluginsInstalledOnThisKiosk =>
      'Aucun plugin installé sur ce kiosque';

  @override
  String get fleetKiosksOnThisProfileInstallTheseAndTakeTheir =>
      'Les kiosques avec ce profil les installent et reprennent leurs réglages de ce kiosque.';

  @override
  String get fleetUpdateTheFleet => 'Mettre à jour la flotte';

  @override
  String get fleetUpdateTheWholeFleetToTheKioskSatelliteVersion =>
      'Mettre à jour toute la flotte vers la version de Kiosk Satellite exécutée sur le leader.';

  @override
  String get fleetKeepFollowersOnThisVersion =>
      'Garder les suiveurs sur cette version';

  @override
  String get fleetAutomaticallyUpdateAllFollowersToTheKioskSatelliteVersion =>
      'Mettre automatiquement à jour tous les suiveurs vers la version de Kiosk Satellite exécutée sur le leader.';

  @override
  String get fleetNothingToUpdate => 'Rien à mettre à jour';

  @override
  String get fleetUpdating => 'Mise à jour en cours';

  @override
  String fleetNamesInstalling(String names) {
    return '$names en cours d\'installation.';
  }

  @override
  String get fleetSearchUpdates =>
      'Installer la version proposée à chaque suiveur, puis sur ce kiosque.';

  @override
  String get gestureAction => 'Action';

  @override
  String get gestureNavigate => 'Aller à une vue du tableau de bord';

  @override
  String get gestureUrl => 'Ouvrir une page web';

  @override
  String get gestureCameraView => 'Afficher une vue caméra';

  @override
  String get gestureLauncher => 'Ouvrir le lanceur d\'applications';

  @override
  String get gestureIntercomOpen => 'Ouvrir Appeler un kiosque';

  @override
  String get gestureIntercomCall => 'Appeler un kiosque';

  @override
  String get gestureIntercomHangup => 'Terminer l\'appel d\'interphone';

  @override
  String get gestureIntercomAnswer => 'Accepter l\'appel d\'interphone';

  @override
  String get gestureIntercomDecline => 'Refuser l\'appel d\'interphone';

  @override
  String get gestureAlarmStop => 'Arrêter l\'alarme';

  @override
  String get gestureAlarmSnooze => 'Reporter l\'alarme';

  @override
  String get gestureScreensaver => 'Démarrer l\'économiseur d\'écran';

  @override
  String get gestureScreensaverStop => 'Arrêter l\'économiseur d\'écran';

  @override
  String get gestureHoldMode => 'Basculer le mode maintien';

  @override
  String get gestureToggleEntity => 'Basculer';

  @override
  String get gestureRefresh => 'Actualiser le tableau de bord';

  @override
  String get gestureMediaPlayPause => 'Lire ou mettre en pause le média';

  @override
  String get gestureHaKiosk => 'Basculer le mode kiosque HA';

  @override
  String get gesturePluginRun => 'Exécuter une action de plugin';

  @override
  String get gestureLaunchApp => 'Ouvrir une autre application';

  @override
  String get gestureDeepLink => 'Ouvrir un lien profond';

  @override
  String get gestureAndroidSettings => 'Ouvrir les paramètres Android';

  @override
  String get gestureOpenCalendar => 'Ouvrir le calendrier';

  @override
  String get gestureOpenMusicLibrary => 'Ouvrir la bibliothèque musicale';

  @override
  String get gestureService => 'Appeler un service';

  @override
  String get gestureScript => 'Exécuter un script';

  @override
  String get gestureAutomation => 'Déclencher une automatisation';

  @override
  String get gestureEvent => 'Déclencher un événement';

  @override
  String get gesturePluginAction => 'Action de plugin';

  @override
  String get gesturePluginActions => 'Actions de plugin';

  @override
  String get gesturePluginHelp =>
      'Activez d\'abord un plugin proposant des actions dans le Gestionnaire de plugins.';

  @override
  String get gesturePluginFailed =>
      'Impossible de charger les actions de plugin.';

  @override
  String get gestureUrlError => 'Saisissez une URL http(s) complète.';

  @override
  String get gesturePackage => 'Nom du package';

  @override
  String get gesturePackageError => 'Saisissez un nom de package.';

  @override
  String get gestureUriError => 'Saisissez un URI complet.';

  @override
  String get gestureCameraTitle => 'Vue caméra';

  @override
  String gestureCameraShow(String name) {
    return 'Afficher $name';
  }

  @override
  String get gestureCameraClose => 'Fermer la vue caméra';

  @override
  String get gestureCameraEmpty =>
      'Aucune vue caméra configurée pour l\'instant.';

  @override
  String get gestureIntercomEmpty =>
      'Aucun kiosque trouvé sur le réseau pour l\'instant.';

  @override
  String get gestureVoiceWake => 'Lancer une commande vocale';

  @override
  String get gestureVoiceStop => 'Arrêter l\'assistant vocal';

  @override
  String get gestureVoiceMute => 'Couper ou rétablir le son de Voice Satellite';

  @override
  String get gestureOpenAlarmList => 'Ouvrir la liste des alarmes';

  @override
  String get gestureOpenTimers => 'Ouvrir les minuteurs';

  @override
  String get gestureOpenNextAlarm => 'Ouvrir la prochaine alarme';

  @override
  String gestureDescribeCornerTaps(String count, String corner) {
    return '$count appuis dans le coin $corner';
  }

  @override
  String gestureDescribeCornerHold(String corner, String seconds) {
    return 'Maintenir le coin $corner pendant $seconds s';
  }

  @override
  String gestureDescribeFingerDouble(String count) {
    return 'Double appui à $count doigts';
  }

  @override
  String gestureDescribeFingerTap(String count) {
    return 'Appui à $count doigts';
  }

  @override
  String gestureDescribeFingerHold(String count, String seconds) {
    return 'Maintien à $count doigts pendant $seconds s';
  }

  @override
  String gestureDescribeSequence(String sequence) {
    return 'Séquence de coins : $sequence';
  }

  @override
  String gestureDescribeClaps(String count) {
    return '$count claquements de mains';
  }

  @override
  String get gestureDescribeOpenHand => 'Montrer une main ouverte';

  @override
  String gestureDescribeOneFinger(String count) {
    return 'Montrer $count doigt';
  }

  @override
  String gestureDescribeFingers(String count) {
    return 'Montrer $count doigts';
  }

  @override
  String get gestureTopLeft => 'en haut à gauche';

  @override
  String get gestureTopRight => 'en haut à droite';

  @override
  String get gestureBottomLeft => 'en bas à gauche';

  @override
  String get gestureBottomRight => 'en bas à droite';

  @override
  String gestureGoTo(String value) {
    return 'Aller à $value';
  }

  @override
  String gestureOpen(String value) {
    return 'Ouvrir $value';
  }

  @override
  String get gestureCameraToggle => 'Basculer la vue caméra';

  @override
  String gestureCameraToggleName(String name) {
    return 'Basculer la vue caméra $name';
  }

  @override
  String gestureCall(String value) {
    return 'Appeler $value';
  }

  @override
  String gestureOpenApp(String package) {
    return 'Ouvrir l\'application $package';
  }

  @override
  String gestureRun(String value) {
    return 'Exécuter $value';
  }

  @override
  String gestureTriggerAction(String value) {
    return 'Déclencher $value';
  }

  @override
  String gestureFireEvent(String value) {
    return 'Déclencher l\'événement $value';
  }

  @override
  String gestureDescribeButtonPress(String button) {
    return 'Appuyer sur le bouton $button';
  }

  @override
  String gestureDescribeButtonDouble(String button) {
    return 'Appuyer deux fois sur le bouton $button';
  }

  @override
  String gestureDescribeButtonHold(String button) {
    return 'Maintenir le bouton $button';
  }

  @override
  String get gestureValid => 'Tout semble correct.';

  @override
  String get gestureValidationFailed => 'Impossible de valider.';

  @override
  String gestureDomainMissing(String value) {
    return 'Domaine $value introuvable.';
  }

  @override
  String gestureServiceMissing(String value) {
    return 'Service $value introuvable.';
  }

  @override
  String gestureEntityMissing(String value) {
    return 'Entité $value introuvable.';
  }

  @override
  String gestureEntityRequired(String domain) {
    return 'Saisissez une entité $domain.*.';
  }

  @override
  String get gestureScriptEntity => 'Entité de script';

  @override
  String get gestureAutomationEntity => 'Entité d\'automatisation';

  @override
  String get gestureEntityOptional => 'Entité (facultative)';

  @override
  String get gestureServiceData => 'Données du service (facultatives)';

  @override
  String get gestureServiceTitle => 'Appeler un service Home Assistant';

  @override
  String get gestureServiceJson =>
      'Les données du service doivent être un objet JSON.';

  @override
  String get gestureEventType => 'Type d\'événement';

  @override
  String get gestureEventData => 'Données de l\'événement (facultatives)';

  @override
  String get gestureEventTitle => 'Déclencher un événement Home Assistant';

  @override
  String get gestureEventRequired => 'Le type d\'événement est requis.';

  @override
  String get gestureEventJson =>
      'Les données de l\'événement doivent être un objet JSON.';

  @override
  String get gestureServiceSearch => 'Rechercher des services';

  @override
  String get gestureServiceChoose => 'Choisir un service';

  @override
  String get gestureServiceNoEntity => 'Non utilisé par ce service';

  @override
  String get gestureTester => 'Testeur de gestes de la main';

  @override
  String get gestureOpenTester => 'Ouvrir le testeur';

  @override
  String get gestureCameraFirst =>
      'Activez d\'abord la caméra dans les paramètres Caméra.';

  @override
  String get gestureTesterHelp =>
      'Observez quels doigts la caméra détecte, pour apprendre à positionner votre main.';

  @override
  String get gestureHandHelp =>
      'Levez la main à hauteur d\'épaule, paume face à la caméra, doigts écartés. Repliez complètement un doigt pour le retirer du décompte. Repliez le pouce contre la paume pour afficher quatre : le pouce ne compte que main ouverte.';

  @override
  String get gestureTesterPaused =>
      'Les gestes ne se déclenchent pas tant que le testeur est ouvert.';

  @override
  String get gestureShowHand => 'Montrez une main à la caméra.';

  @override
  String gestureTesterTrigger(String action) {
    return 'Déclenche : $action';
  }

  @override
  String get gestureNoCount => 'Aucun geste n\'utilise ce nombre.';

  @override
  String get gestureNoHand => 'Aucune main visible';

  @override
  String get gestureReadingHand => 'Lecture de la main';

  @override
  String get gestureNoFingers => 'Aucun doigt levé';

  @override
  String gestureHandsCount(String count) {
    return '$count mains visibles, lecture de la plus grande.';
  }

  @override
  String get gestureTesterSearch =>
      'Un aperçu en direct des doigts que la caméra détecte.';

  @override
  String get gestureHoldConfirmed => 'Maintien confirmé';

  @override
  String gestureHoldProgress(String progress) {
    return 'Progression du maintien : $progress';
  }

  @override
  String gestureTesterHoldDuration(String duration) {
    return 'Durée de maintien : $duration';
  }

  @override
  String get gestureHaServiceKind => 'Service Home Assistant';

  @override
  String get gestureHaScriptKind => 'Script Home Assistant';

  @override
  String get gestureHaAutomationKind => 'Automatisation Home Assistant';

  @override
  String get gestureHaEventKind => 'Événement Home Assistant';

  @override
  String gestureRan(String value) {
    return '$value exécuté';
  }

  @override
  String gestureRunFailed(String value) {
    return 'Impossible d\'exécuter $value';
  }

  @override
  String gestureCalled(String value) {
    return '$value appelé';
  }

  @override
  String gestureCallFailed(String value) {
    return 'Impossible d\'appeler $value';
  }

  @override
  String gestureTriggered(String value) {
    return '$value déclenché';
  }

  @override
  String gestureTriggerFailed(String value) {
    return 'Impossible de déclencher $value';
  }

  @override
  String gestureFired(String value) {
    return 'Événement $value déclenché';
  }

  @override
  String gestureFireFailed(String value) {
    return 'Impossible de déclencher l\'événement $value';
  }

  @override
  String get gestureDone => 'Terminé';

  @override
  String get gestureFailed => 'Échec';

  @override
  String get gestureEdit => 'Modifier le geste';

  @override
  String get gestureTrigger => 'Geste';

  @override
  String get gestureCornerTaps => 'Appuis dans un coin';

  @override
  String get gestureCornerHold => 'Maintenir un coin';

  @override
  String get gestureFingerTaps => 'Appui à plusieurs doigts';

  @override
  String get gestureFingerHold => 'Maintien à plusieurs doigts';

  @override
  String get gestureSequence => 'Séquence de coins';

  @override
  String get gestureClaps => 'Claquements de mains';

  @override
  String get gestureShowFingers => 'Montrer des doigts';

  @override
  String get gestureCorner => 'Coin';

  @override
  String get gestureCornerTl => 'Coin supérieur gauche';

  @override
  String get gestureCornerTr => 'Coin supérieur droit';

  @override
  String get gestureCornerBl => 'Coin inférieur gauche';

  @override
  String get gestureCornerBr => 'Coin inférieur droit';

  @override
  String get gestureTaps => 'Appuis';

  @override
  String get gestureTaps2 => '2 appuis';

  @override
  String get gestureTaps3 => '3 appuis';

  @override
  String get gestureTaps4 => '4 appuis';

  @override
  String get gestureFingers => 'Doigts';

  @override
  String get gestureFinger1 => '1 doigt';

  @override
  String get gestureFinger2 => '2 doigts';

  @override
  String get gestureFinger3 => '3 doigts';

  @override
  String get gestureFinger4 => '4 doigts';

  @override
  String get gestureOpenHand5 => 'Main ouverte (5)';

  @override
  String get gestureSingleTap => 'Appui simple';

  @override
  String get gestureDoubleTap => 'Double appui';

  @override
  String gestureHoldDuration(String seconds) {
    return 'Maintenir $seconds s';
  }

  @override
  String get gestureCameraHelp =>
      'Nécessite la caméra activée et un environnement bien éclairé.';

  @override
  String get gestureUnavailable => 'Non disponible sur cet appareil.';

  @override
  String get gestureClaps2 => '2 claquements de mains';

  @override
  String get gestureClaps3 => '3 claquements de mains';

  @override
  String get gestureClaps4 => '4 claquements de mains';

  @override
  String get gestureClapHelp =>
      'Les claquements sont entendus via le microphone, avec ou sans détection du mot de réveil.';

  @override
  String get gestureSequenceHelp =>
      'Appuyez sur les coins dans l\'ordre (2 à 8 étapes).';

  @override
  String get gestureRemoveStep => 'Supprimer la dernière étape';

  @override
  String get gestureUndo => 'Annuler';

  @override
  String get gestureChooseAction => 'Choisir une action';

  @override
  String get gestureActionHelp => 'Ce que ce geste déclenche.';

  @override
  String get gestureChangeHelp => 'Appuyez pour changer.';

  @override
  String get gestureChooseError => 'Choisissez une action.';

  @override
  String get gestureSequenceError => 'Ajoutez au moins deux coins.';

  @override
  String get gesturePluginTrigger => 'Déclencheur de plugin';

  @override
  String get gesturePluginTriggerField => 'Déclencheur';

  @override
  String get gesturePluginTriggerHelp =>
      'Activez d\'abord un plugin proposant des déclencheurs dans le Gestionnaire de plugins.';

  @override
  String get gestureButton => 'Bouton';

  @override
  String get gesturePress => 'Appui';

  @override
  String get gestureDoublePress => 'Double appui';

  @override
  String get gestureHoldPress => 'Maintien';

  @override
  String get gestureButtonDefaults =>
      'Un appui qu\'aucun geste n\'utilise garde sa fonction : Action répond, arrête ou ignore ce qui sonne et sinon lance une commande vocale, Micro coupe Voice Satellite et les boutons de volume changent le volume.';

  @override
  String get intercomCall => 'Appeler';

  @override
  String get intercomNoReady => 'Aucun kiosque n\'est prêt.';

  @override
  String get intercomOneReady => '1 kiosque est prêt.';

  @override
  String intercomManyReady(String count) {
    return '$count kiosques sont prêts.';
  }

  @override
  String get intercomCallKiosk => 'Appeler un kiosque';

  @override
  String get intercomAnnounceAll => 'Annoncer à tous';

  @override
  String get intercomAnnounceHelp =>
      'Parler à tous les kiosques. Dans un seul sens.';

  @override
  String intercomMissedFrom(String name) {
    return 'Appel manqué de $name';
  }

  @override
  String intercomRangFor(String seconds) {
    return 'A sonné pendant $seconds secondes.';
  }

  @override
  String get intercomCallBack => 'Rappeler';

  @override
  String get intercomDeclined => 'Refusé';

  @override
  String get intercomBusy => 'Occupé';

  @override
  String get intercomPeerOff => 'Son interphone est désactivé';

  @override
  String get intercomPeerKey => 'Clé d\'interphone différente';

  @override
  String get intercomNoAnswer => 'Pas de réponse';

  @override
  String get intercomDidNotAnswer => 'N\'a pas répondu';

  @override
  String get intercomConnectionLost => 'La connexion a été perdue';

  @override
  String get intercomVoiceFailed => 'La liaison vocale a échoué';

  @override
  String get intercomCancelled => 'Annulé';

  @override
  String get intercomPageMic => 'La page a pris le microphone';

  @override
  String get intercomNobody => 'Personne n\'a pu répondre';

  @override
  String get intercomDone => 'Terminé';

  @override
  String get intercomEnded => 'Appel terminé';

  @override
  String get intercomMaxDurationReached => 'Durée maximale d\'appel atteinte';

  @override
  String get intercomAnnouncement => 'Annonce';

  @override
  String get intercomAnnouncingOne => 'Annonce à 1 kiosque';

  @override
  String intercomAnnouncingMany(String count) {
    return 'Annonce à $count kiosques';
  }

  @override
  String get intercomIsCalling => 'appelle';

  @override
  String get intercomIsAnnouncing => 'fait une annonce';

  @override
  String get intercomCalling => 'Appel en cours…';

  @override
  String intercomAnswersWithCameraIn(String seconds) {
    return 'Caméra activée dans $seconds s';
  }

  @override
  String intercomAnswersIn(String seconds) {
    return 'Réponse dans $seconds s';
  }

  @override
  String get intercomRinging => 'Sonnerie en cours';

  @override
  String get intercomConnecting => 'Connexion…';

  @override
  String intercomDoneDuration(String duration) {
    return 'Terminé, $duration';
  }

  @override
  String intercomEndedDuration(String duration) {
    return 'Appel terminé, $duration';
  }

  @override
  String get intercomDecline => 'Refuser';

  @override
  String get intercomAnswer => 'Répondre';

  @override
  String get intercomEveryKiosk => 'Tous les kiosques';

  @override
  String get intercomStop => 'Arrêter';

  @override
  String intercomHearsYou(String name) {
    return '$name vous entend';
  }

  @override
  String get intercomAllHearYou => 'Tous les kiosques vous entendent';

  @override
  String get intercomHoldHelp => 'Maintenez pour parler, relâchez pour écouter';

  @override
  String get intercomMuted => 'Coupé';

  @override
  String get intercomMute => 'Couper';

  @override
  String get intercomEnd => 'Terminer';

  @override
  String get intercomReply => 'Répondre';

  @override
  String get intercomDismiss => 'Ignorer';

  @override
  String get intercomCallAgain => 'Rappeler';

  @override
  String get intercomDashboardMic =>
      'Le tableau de bord occupe le microphone, écoute uniquement.';

  @override
  String get intercomMicDenied => 'Microphone non accordé, écoute uniquement.';

  @override
  String get intercomHoldTalk => 'Maintenez pour parler';

  @override
  String get intercomPlaying => 'Lecture en cours';

  @override
  String get intercomAKiosk => 'un kiosque';

  @override
  String intercomCallingName(String name) {
    return 'Appel vers $name';
  }

  @override
  String intercomNameCalling(String name) {
    return '$name appelle';
  }

  @override
  String intercomInCallName(String name) {
    return 'En communication avec $name';
  }

  @override
  String intercomNameAnnouncing(String name) {
    return '$name fait une annonce';
  }

  @override
  String intercomHaMessage(String message) {
    return 'Home Assistant : $message';
  }

  @override
  String get intercomEndCall => 'Terminer l\'appel';

  @override
  String get intercomVoiceCall => 'Appel vocal';

  @override
  String get intercomVideoCall => 'Appel vidéo';

  @override
  String get intercomVoiceOnly => 'Voix seule';

  @override
  String get intercomVideoAnswer => 'Vidéo';

  @override
  String get intercomSwitchCamera => 'Changer de caméra';

  @override
  String get intercomCameraButton => 'Caméra';

  @override
  String get intercomCameraOff => 'Caméra désactivée';

  @override
  String get intercomYourCameraOff => 'Votre caméra est désactivée';

  @override
  String get intercomVideoReconnecting => 'Reconnexion de la vidéo…';

  @override
  String get intercomCameraOffNotice =>
      'La caméra est désactivée. Ce kiosque peut afficher la vidéo, mais pas l\'envoyer.';

  @override
  String get intercomCallFailed => 'Impossible d\'appeler';

  @override
  String get intercomKeyFailed => 'Impossible de changer la clé';

  @override
  String get intercomBroadcastFailed => 'Impossible de parler à tout le monde';

  @override
  String get intercomDeviceNoAnswer => 'L\'appareil n\'a pas répondu.';

  @override
  String get intercomUnknownKiosk => 'kiosque inconnu';

  @override
  String get intercomNothingRinging => 'rien ne sonne';

  @override
  String get intercomNoCall => 'aucun appel';

  @override
  String get intercomDisabled => 'l\'interphone est désactivé';

  @override
  String get intercomNeedsRemote => 'nécessite l\'administration à distance';

  @override
  String get intercomNeedsDiscovery =>
      'l\'interphone nécessite l\'administration à distance et Trouver d\'autres kiosques';

  @override
  String get intercomAlreadyCalling => 'déjà en communication';

  @override
  String get intercomNoReadyError => 'aucun kiosque n\'est prêt';

  @override
  String get intercomKeyLength =>
      'une clé doit comporter au moins 16 caractères';

  @override
  String get intercomMicHeld => 'la page occupe le microphone';

  @override
  String get intercomMicPermission => 'microphone non accordé';

  @override
  String get intercomCallerNoAnswer => 'l\'appelant n\'a pas répondu';

  @override
  String get intercomMissedcall => 'Appel manqué';

  @override
  String get intercomListening => 'En écoute';

  @override
  String get intercomAnnouncementsoff => 'Annonces désactivées';

  @override
  String get intercomEncryptionMismatch => 'Chiffrement incompatible';

  @override
  String get intercomEncryptionMismatchHelp =>
      'Les paramètres de chiffrement ne correspondent pas. Activez Chiffrer les communications sur tous les kiosques participant à l’appel.';

  @override
  String get kioskBackClose =>
      'Appuyez à nouveau sur retour pour fermer l\'application';

  @override
  String get kioskBackAgain =>
      'Appuyez à nouveau sur retour pour revenir en arrière';

  @override
  String get kioskHoldOn => 'Mode maintien activé';

  @override
  String get kioskHoldOff => 'Mode maintien désactivé';

  @override
  String get kioskHoldNotice =>
      'La vue actuelle reste affichée jusqu\'à la désactivation du mode.';

  @override
  String get kioskDownloadComplete => 'Téléchargement terminé';

  @override
  String get kioskDownloadFailed => 'Échec du téléchargement';

  @override
  String get kioskDownload => 'Télécharger';

  @override
  String get kioskDownloading => 'Téléchargement en cours';

  @override
  String get kioskOpen => 'Ouvrir';

  @override
  String get kioskTip => 'Astuce';

  @override
  String get kioskMenuHint =>
      'Balayez depuis le bord gauche pour ouvrir le menu.';

  @override
  String get kioskUnknownLink => 'Lien de kiosque inconnu';

  @override
  String get kioskOpenAppFailed => 'Impossible d\'ouvrir l\'application';

  @override
  String get kioskWebViewMissing =>
      'Android System WebView n\'est pas installé';

  @override
  String get kioskWebViewMissingHelp =>
      'Cet appareil n\'a pas de fournisseur WebView, Home Assistant ne peut donc pas être affiché. Installez Android System WebView ou Chrome, puis redémarrez Kiosk Satellite.';

  @override
  String get kioskDuraSpeedBlocking => 'DuraSpeed bloque le tableau de bord';

  @override
  String get kioskDuraSpeedBlockingHelp =>
      'Le DuraSpeed de cette tablette empêche le démarrage du moteur de rendu du tableau de bord, et certaines tablettes n\'offrent aucune page de réglages pour lui. Désactivez-le une fois par adb, puis redémarrez Kiosk Satellite :';

  @override
  String get kioskPinTitle => 'Code PIN du kiosque';

  @override
  String get kioskPinHint => 'Code PIN';

  @override
  String get kioskWrongPin => 'Code PIN incorrect';

  @override
  String get kioskUnlock => 'Déverrouiller';

  @override
  String get lockdownScreenLocked => 'L\'écran est verrouillé';

  @override
  String get logsWebConsole => 'Console web';

  @override
  String get logsDock => 'Ancrer par-dessus la page en direct';

  @override
  String get logsNoOutput => 'Aucune sortie console pour l\'instant';

  @override
  String get logsShareSubject => 'Journal de la console Kiosk Satellite';

  @override
  String get logsInput => 'Exécuter du JavaScript dans la page';

  @override
  String get logsInputHistory =>
      'Exécuter du JavaScript dans la page (Entrée pour exécuter, Haut/Bas pour l\'historique)';

  @override
  String get logsRun => 'Exécuter';

  @override
  String get logsEvaluationFailed => 'échec de l\'évaluation';

  @override
  String get logsDeviceUnreachable => 'appareil injoignable';

  @override
  String logsEntries(String count) {
    return '$count entrées';
  }

  @override
  String get logsCopyLog => 'Copier le journal';

  @override
  String get logsShareLog => 'Partager le journal';

  @override
  String get logsCopied => 'Copié';

  @override
  String get logsCopyFailed => 'Impossible de copier';

  @override
  String get logsOnClipboard => 'Le journal est dans le presse-papiers.';

  @override
  String get logsConsoleOnClipboard =>
      'Le journal de la console est dans le presse-papiers.';

  @override
  String get logsSystemLog =>
      'Journal système Android pour cette application (les plantages s\'y trouvent)';

  @override
  String get logsErrors => 'Erreurs et plantages';

  @override
  String get logsWarnings => 'Avertissements';

  @override
  String get logsInfo => 'Info et débogage';

  @override
  String get logsNoMatches =>
      'Aucune ligne correspondante. Activez plus de types ci-dessus pour voir le journal complet.';

  @override
  String get logsUnavailable => 'logcat indisponible';

  @override
  String logsReadFailed(String error) {
    return 'Impossible de lire logcat : $error';
  }

  @override
  String get logsUnknown => 'inconnu';

  @override
  String get libraryTitle => 'Bibliothèque musicale';

  @override
  String get librarySource => 'Source';

  @override
  String get librarySourceMa => 'Music Assistant';

  @override
  String get librarySourceHa => 'Home Assistant';

  @override
  String get librarySourceSonos => 'Sonos';

  @override
  String get librarySourceMaHint => 'Bibliothèque, recherche et radio';

  @override
  String get librarySourceHaHint => 'Médias de chaque enceinte';

  @override
  String get librarySourceSonosHint => 'Favoris et playlists';

  @override
  String get libraryDiscover => 'Découvrir';

  @override
  String get librarySearch => 'Rechercher';

  @override
  String get libraryBrowse => 'Parcourir';

  @override
  String get libraryLibrary => 'Bibliothèque';

  @override
  String get libraryArtists => 'Artistes';

  @override
  String get libraryAlbums => 'Albums';

  @override
  String get libraryTracks => 'Titres';

  @override
  String get libraryGenres => 'Genres';

  @override
  String get libraryPlaylists => 'Playlists';

  @override
  String get libraryRadio => 'Radio';

  @override
  String get libraryPodcasts => 'Podcasts';

  @override
  String get libraryAudiobooks => 'Livres audio';

  @override
  String get libraryFavorites => 'Favoris';

  @override
  String get librarySonosPlaylists => 'Playlists Sonos';

  @override
  String get libraryRecentlyPlayed => 'Écoutés récemment';

  @override
  String get libraryRecentlyAdded => 'Ajoutés récemment';

  @override
  String get librarySort => 'Trier';

  @override
  String get librarySortAToZ => 'De A à Z';

  @override
  String get librarySortZToA => 'De Z à A';

  @override
  String get librarySortMostPlayed => 'Les plus écoutés';

  @override
  String get libraryAlbumArtistsOnly => 'Artistes d\'album uniquement';

  @override
  String get libraryKindGenre => 'Genre';

  @override
  String get libraryBrowseByGenre => 'Parcourir par genre';

  @override
  String get settingLibraryTextScaleDescription =>
      'Taille des titres, noms et libellés de la bibliothèque.';

  @override
  String get settingLibrarySquareArtworkTitle => 'Images carrées';

  @override
  String get settingLibrarySquareArtworkDescription =>
      'Affiche les artistes en vignettes carrées, comme les albums et les playlists.';

  @override
  String get settingLibraryGridDensityTitle => 'Densité de la grille';

  @override
  String get settingLibraryGridDensityDescription =>
      'Taille des vignettes de la bibliothèque. Compacte en affiche plus par ligne.';

  @override
  String get settingLibraryPlaylistOrderTitle =>
      'Ordre des titres des playlists';

  @override
  String get settingLibraryPlaylistOrderDescription =>
      'Ordre des titres dans les playlists Music Assistant, dans la liste et à la lecture.';

  @override
  String get libraryPlaylistOrderPlaylist => 'Ordre de la playlist';

  @override
  String get libraryPlaylistOrderNewest => 'Plus récents d’abord';

  @override
  String get settingLibrarySourcePickerTitle =>
      'Afficher le choix de la source';

  @override
  String get settingLibrarySourcePickerDescription =>
      'Affiche le choix de la source dans la bibliothèque. Désactivez-le pour garder la bibliothèque sur la source choisie plus haut.';

  @override
  String get settingLibrarySpeakerPillDescription =>
      'Affiche le choix de l’enceinte en haut de la bibliothèque.';

  @override
  String get settingLibraryHiddenTitle => 'Afficher les listes et les dossiers';

  @override
  String get settingLibraryHiddenDescription =>
      'Choisissez ce que la bibliothèque affiche dans Bibliothèque et Parcourir.';

  @override
  String libraryHiddenCount(String count) {
    return 'Masqués : $count';
  }

  @override
  String get libraryDensityComfortable => 'Confortable';

  @override
  String get libraryDensityStandard => 'Standard';

  @override
  String get libraryDensityCompact => 'Compacte';

  @override
  String get settingLibraryNavigationTitle => 'Navigation';

  @override
  String get settingLibraryNavigationDescription =>
      'Barre latérale ou barre d\'icônes sur une tablette. Automatique utilise la barre d\'icônes en portrait.';

  @override
  String get libraryNavigationSidebar => 'Barre latérale';

  @override
  String get libraryNavigationRail => 'Barre d\'icônes';

  @override
  String get libraryMoreResults => 'Autres résultats';

  @override
  String get libraryTopTracks => 'Titres populaires';

  @override
  String get libraryKindArtist => 'Artiste';

  @override
  String get libraryKindAlbum => 'Album';

  @override
  String get libraryKindTrack => 'Titre';

  @override
  String get libraryKindPlaylist => 'Playlist';

  @override
  String get libraryKindRadio => 'Radio';

  @override
  String get libraryKindPodcast => 'Podcast';

  @override
  String get libraryKindEpisode => 'Épisode';

  @override
  String get libraryKindAudiobook => 'Livre audio';

  @override
  String get libraryOneTrack => '1 titre';

  @override
  String libraryTrackCount(String count) {
    return '$count titres';
  }

  @override
  String libraryMinutes(String minutes) {
    return '$minutes min';
  }

  @override
  String libraryHoursMinutes(String hours, String minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get librarySearchHint => 'Artistes, albums, titres';

  @override
  String get librarySearchClear => 'Effacer la recherche';

  @override
  String get librarySearchAll => 'Tout';

  @override
  String get librarySearchPrompt =>
      'Recherchez des artistes, des albums, des titres et plus encore.';

  @override
  String get libraryEmpty => 'Rien ici pour l’instant.';

  @override
  String get libraryLoadFailed => 'Impossible de charger ce contenu.';

  @override
  String get libraryNoSource =>
      'Configurez Music Assistant, Home Assistant ou une enceinte Sonos pour parcourir de la musique.';

  @override
  String get libraryHaPickSpeaker =>
      'Choisissez une enceinte pour voir les médias qu’elle peut lire.';

  @override
  String get libraryChooseSpeaker => 'Choisir une enceinte';

  @override
  String get libraryPickSpeakerHint => 'Choisissez l’enceinte de lecture.';

  @override
  String get libraryPlay => 'Lire';

  @override
  String get libraryOpenNowPlaying => 'Ouvrir En cours de lecture';

  @override
  String get libraryNothingPlaying => 'Aucune lecture en cours';

  @override
  String get libraryMore => 'Plus d’options';

  @override
  String get libraryPlayNow => 'Lire maintenant';

  @override
  String get libraryPlayNext => 'Lire ensuite';

  @override
  String get libraryAddToQueue => 'Ajouter à la file d’attente';

  @override
  String get libraryStartRadio => 'Lancer la radio';

  @override
  String get libraryGoToArtist => 'Aller à l’artiste';

  @override
  String get libraryAddFavorite => 'Ajouter aux favoris';

  @override
  String get libraryRemoveFavorite => 'Retirer des favoris';

  @override
  String get libraryAddedFavorite => 'Ajouté aux favoris';

  @override
  String get libraryRemovedFavorite => 'Retiré des favoris';

  @override
  String get libraryFavoriteFailed => 'Impossible de modifier les favoris';

  @override
  String get libraryPlaysNext => 'Lu ensuite';

  @override
  String get libraryAddedToQueue => 'Ajouté à la file d’attente';

  @override
  String get libraryView => 'Afficher';

  @override
  String get libraryPlayFailed => 'Impossible de lancer la lecture';

  @override
  String get librarySpeakers => 'Enceintes';

  @override
  String get libraryPlayingOn => 'Lecture sur';

  @override
  String get libraryOtherSpeakers => 'Autres enceintes';

  @override
  String get libraryNoOtherSpeakers => 'Aucune autre enceinte.';

  @override
  String get libraryThisDevice => 'Cet appareil';

  @override
  String get libraryUnavailable => 'Indisponible';

  @override
  String get libraryGroup => 'Grouper';

  @override
  String get libraryGroupAll => 'Groupe';

  @override
  String libraryGroupWith(String speaker) {
    return 'Grouper avec $speaker';
  }

  @override
  String get libraryGroupHint =>
      'Les enceintes groupées lisent la même musique de façon synchronisée.';

  @override
  String get libraryMove => 'Déplacer';

  @override
  String get libraryMoveTo => 'Déplacer la musique vers';

  @override
  String get libraryMoveHint =>
      'La file d\'attente continue sur l\'enceinte choisie.';

  @override
  String get libraryMoveFailed => 'La musique n\'a pas été déplacée.';

  @override
  String get libraryMoved => 'Musique déplacée';

  @override
  String libraryMovedTo(String speaker) {
    return 'Lecture sur $speaker';
  }

  @override
  String libraryGroupName(String speaker, String count) {
    return '$speaker + $count';
  }

  @override
  String get settingKioskAllowMusicLibraryDescription =>
      'Parcourir la musique et la lire sur une enceinte.';

  @override
  String get libraryPageHint =>
      'Parcourir la musique et la lire sur une enceinte';

  @override
  String get settingLibrarySourceDescription =>
      'D’où la bibliothèque liste la musique. Automatique commence par la source de l’enceinte suivie par En cours de lecture.';

  @override
  String get settingLibraryNowPlayingButtonTitle =>
      'Afficher dans En cours de lecture';

  @override
  String get settingLibraryNowPlayingButtonDescription =>
      'Ajoute un bouton Bibliothèque musicale à côté du bouton de fermeture.';

  @override
  String get libraryQueueTitle => 'File d’attente';

  @override
  String get libraryCloseQueue => 'Fermer la file d’attente';

  @override
  String get libraryClear => 'Vider';

  @override
  String get libraryClearQueueTitle => 'Vider la file d’attente ?';

  @override
  String get libraryClearQueueMessage =>
      'La musique s’arrête et tous les titres quittent la file d’attente.';

  @override
  String get libraryRemoveFromQueue => 'Retirer de la file d’attente';

  @override
  String get libraryReorder => 'Faites glisser pour réorganiser';

  @override
  String get libraryQueueFailed => 'Impossible de modifier la file d’attente';

  @override
  String get libraryVoiceSection => 'Commande vocale';

  @override
  String get libraryVoiceManage => 'Gérer la musique avec Voice Satellite';

  @override
  String get libraryVoiceHint =>
      'Nécessite le blueprint de musique de Kiosk Satellite et un agent de conversation LLM dans Home Assistant.';

  @override
  String get musicPickerTitle => 'Choisir la musique';

  @override
  String get musicPickerSearchHint => 'Rechercher de la musique';

  @override
  String get musicPickerMusicFrom => 'Musique depuis';

  @override
  String get musicPickerPlaysOn => 'Diffuser sur';

  @override
  String musicPickerSourceLabel(String name) {
    return 'Source : $name';
  }

  @override
  String musicPickerSpeakerLabel(String name) {
    return 'Diffuser sur : $name';
  }

  @override
  String get musicPickerRandom => 'Aléatoire';

  @override
  String get musicPickerRandomHint => 'Un nouveau choix à chaque lecture';

  @override
  String get musicPickerAnyTrack => 'N\'importe quel titre';

  @override
  String get musicPickerAnyFavorite => 'N\'importe quel favori';

  @override
  String get musicPickerAnyPlaylist => 'N\'importe quelle playlist';

  @override
  String get musicPickerAnyAlbum => 'N\'importe quel album';

  @override
  String get musicPickerAnyStation => 'N\'importe quelle station de radio';

  @override
  String get musicPickerRandomEach => 'Différent à chaque fois';

  @override
  String get musicPickerWholeAlbum => 'Album entier';

  @override
  String get musicPickerWholePlaylist => 'Playlist entière';

  @override
  String musicPickerWholeArtist(String name) {
    return 'Tout de $name';
  }

  @override
  String get musicPickerWholeFolder => 'Dossier entier';

  @override
  String get musicPickerAllTracks => 'Tous les titres';

  @override
  String get musicPickerShuffle => 'Lecture aléatoire';

  @override
  String get musicPickerPreview => 'Écouter';

  @override
  String get musicPickerStopPreview => 'Arrêter l\'écoute';

  @override
  String get musicPickerPreviewFailed => 'La musique n\'a pas pu être lue';

  @override
  String get musicPickerNothing => 'Rien de choisi';

  @override
  String get musicPickerNothingHint =>
      'Choisissez un titre, un album, une playlist, un artiste ou une station';

  @override
  String get musicPickerFollowsNote =>
      'Lecture en cours passe sur cette enceinte pendant la musique.';

  @override
  String get musicPickerSonosNote =>
      'La musique Sonos se lit uniquement sur les enceintes Sonos.';

  @override
  String get musicPickerNoSpeakers => 'Aucune enceinte disponible';

  @override
  String musicPickerOpen(String title) {
    return 'Ouvrir $title';
  }

  @override
  String get musicPickerKindFolder => 'Dossier';

  @override
  String get offlineDashboard => 'Tableau de bord indisponible';

  @override
  String get offlineNetwork => 'Aucune connexion réseau';

  @override
  String get offlinePageHelp => 'La page n\'a pas pu être chargée.';

  @override
  String get offlineNetworkHelp =>
      'Le tableau de bord reviendra dès que le réseau sera de retour.';

  @override
  String get offlineLost => 'Connexion réseau perdue';

  @override
  String get offlineRestored => 'Connexion réseau rétablie';

  @override
  String get mediaPlay => 'Lecture';

  @override
  String get mediaPause => 'Pause';

  @override
  String get mediaPreviousTrack => 'Morceau précédent';

  @override
  String get mediaNextTrack => 'Morceau suivant';

  @override
  String get mediaPlaying => 'En cours de lecture';

  @override
  String get mediaPaused => 'En pause';

  @override
  String get mediaIdle => 'Inactif';

  @override
  String get mediaStatusUnavailable => 'État indisponible';

  @override
  String get mediaUnknownTrack => 'Morceau inconnu';

  @override
  String mediaStatusSource(String status, String source) {
    return '$status - $source';
  }

  @override
  String get mediaShowVolume => 'Afficher le volume';

  @override
  String get mediaHideVolume => 'Masquer le volume';

  @override
  String get mediaMute => 'Couper le son';

  @override
  String get mediaUnmute => 'Rétablir le son';

  @override
  String get mediaFavoriteAdd => 'Ajouter aux favoris';

  @override
  String get mediaFavoriteRemove => 'Retirer des favoris';

  @override
  String get mediaShuffleOn => 'Activer la lecture aléatoire';

  @override
  String get mediaShuffleOff => 'Désactiver la lecture aléatoire';

  @override
  String get mediaRepeatAll => 'Tout répéter';

  @override
  String get mediaRepeatOne => 'Répéter un morceau';

  @override
  String get mediaRepeatOff => 'Désactiver la répétition';

  @override
  String get mediaShowLyrics => 'Afficher les paroles';

  @override
  String get mediaHideLyrics => 'Masquer les paroles';

  @override
  String get mediaShowQueue => 'Afficher la file d\'attente';

  @override
  String get mediaHideQueue => 'Masquer la file d\'attente';

  @override
  String get mediaVolume => 'Volume';

  @override
  String get mediaPlaybackPosition => 'Position de lecture';

  @override
  String get mediaShowNowPlaying => 'Afficher Lecture en cours';

  @override
  String get mediaShowFloatingPlayer => 'Afficher le lecteur flottant';

  @override
  String get mediaOpenMusicAssistant => 'Ouvrir Music Assistant';

  @override
  String get mediaCannotControl =>
      'commande non prise en charge ou non envoyée';

  @override
  String get mediaAudioHiRes => 'Hi-Res';

  @override
  String get mediaAudioCdQuality => 'Qualité CD';

  @override
  String get mediaAudioLossy => 'Avec perte';

  @override
  String mediaAudioBitDepth(String bits) {
    return '$bits bits';
  }

  @override
  String mediaAudioSampleRate(String rate) {
    return '$rate kHz';
  }

  @override
  String mediaAudioBitRate(String rate) {
    return '$rate kb/s';
  }

  @override
  String get mediaNothingQueued => 'Rien dans la file d\'attente';

  @override
  String get mediaChapters => 'Chapitres';

  @override
  String get mediaNowPlaying => 'Lecture en cours';

  @override
  String get mediaUpNext => 'À suivre';

  @override
  String mediaUnnamedChapter(String number) {
    return 'Chapitre $number';
  }

  @override
  String get mediaGroupLead => 'Dirige le groupe';

  @override
  String get mediaGroupReadFailed => 'Le groupe n\'a pas pu être lu.';

  @override
  String get mediaGroupEmpty =>
      'Aucun autre lecteur avec lequel former un groupe.';

  @override
  String get mediaSpeakerSelection => 'Sélection des enceintes';

  @override
  String pluginCloseWindow(String name) {
    return 'Fermer $name';
  }

  @override
  String get pluginScanTitle => 'Scanner un code';

  @override
  String get pluginScanHelp => 'Placez le code dans le cadre.';

  @override
  String pluginScanSource(String name) {
    return 'Demandé par $name';
  }

  @override
  String get pluginActions => 'Actions';

  @override
  String get pluginKioskDrawer => 'Tiroir du kiosque';

  @override
  String get pluginToAssignAGestureOpenGesturesAndChooseRun =>
      'Pour assigner un geste, ouvrez Gestes et choisissez Exécuter une action de plugin.';

  @override
  String get pluginShowInKioskDrawer => 'Afficher dans le tiroir du kiosque';

  @override
  String get pluginAlsoAvailableWhileLockedIfTheKioskDrawerIs =>
      'Également disponible en mode verrouillé si le tiroir du kiosque est autorisé.';

  @override
  String get pluginExposeToHomeAssistant => 'Exposer à Home Assistant';

  @override
  String get pluginAddsAButtonToTheKioskEsphomeDeviceRequires =>
      'Ajoute un bouton à l\'appareil ESPHome du kiosque. Nécessite ESPHome et les entités natives.';

  @override
  String pluginConfigureName(String name) {
    return 'Configurer $name';
  }

  @override
  String get pluginThePluginDidNotAnswerInTime =>
      'Le plugin n\'a pas répondu à temps.';

  @override
  String get pluginNoChoicesYetRefreshToLookForThem =>
      'Aucun choix pour l\'instant. Actualisez pour en rechercher.';

  @override
  String get pluginThisChoiceIsNoLongerListed =>
      'Ce choix ne figure plus dans la liste.';

  @override
  String get pluginDashboardLink => 'Lien du tableau de bord';

  @override
  String get pluginDashboardLinkHint =>
      'Utilisez ce lien comme action d\'appui d\'un bouton du tableau de bord.';

  @override
  String get pluginPlugin => 'Plugin';

  @override
  String get pluginEnablePlugins => 'Activer les plugins';

  @override
  String
  get pluginPluginsAddAdditionalCommunityDevelopedFeaturesToKioskSatellite =>
      'Les plugins ajoutent des fonctionnalités supplémentaires développées par la communauté à Kiosk Satellite.';

  @override
  String get pluginInstalledPlugins => 'Plugins installés';

  @override
  String get pluginNoPluginsInstalledAddARepositoryToGetStarted =>
      'Aucun plugin installé. Ajoutez un dépôt pour commencer.';

  @override
  String get pluginDeveloperTools => 'Outils de développement';

  @override
  String get pluginCreateAPlugin => 'Créer un plugin';

  @override
  String get pluginLearnHowToCreatePluginsWithTheHelloWorld =>
      'Apprenez à créer des plugins avec le modèle Hello World et la documentation.';

  @override
  String get pluginThisPluginIsNoLongerInstalled =>
      'Ce plugin n\'est plus installé.';

  @override
  String get pluginEnablePluginsToRunThisPlugin =>
      'Activez Plugins pour exécuter ce plugin.';

  @override
  String get pluginEnableThisPluginFromItsEntryRowToRun =>
      'Activez ce plugin depuis sa ligne pour l\'exécuter.';

  @override
  String pluginUninstallName(String name) {
    return 'Désinstaller $name ?';
  }

  @override
  String pluginUninstallNameDetail(String name) {
    return 'Désinstaller $name';
  }

  @override
  String pluginCheckForUpdatesForName(String name) {
    return 'Vérifier les mises à jour pour $name';
  }

  @override
  String pluginAboutName(String name) {
    return 'À propos de $name';
  }

  @override
  String get pluginThisRemovesThePluginAndItsSettings =>
      'Ceci supprime le plugin et ses paramètres.';

  @override
  String get pluginUninstall => 'Désinstaller';

  @override
  String get pluginNoUpdatesAvailable => 'Aucune mise à jour disponible.';

  @override
  String get pluginThisPluginWasInstalledFromZipAndHasNo =>
      'Ce plugin a été installé depuis un ZIP et n\'a pas de README de dépôt.';

  @override
  String get pluginImageUnavailable => 'Image indisponible';

  @override
  String get pluginCouldNotOpenThisLink => 'Impossible d\'ouvrir ce lien.';

  @override
  String pluginEnableName(String name) {
    return 'Activer $name';
  }

  @override
  String get pluginShowPassword => 'Afficher le mot de passe';

  @override
  String get pluginHidePassword => 'Masquer le mot de passe';

  @override
  String get pluginUntitled => 'Sans nom';

  @override
  String get pluginSearchIcons => 'Rechercher des icônes';

  @override
  String get pluginChooseIcon => 'Choisir une icône';

  @override
  String get pluginSearchCameraViews => 'Rechercher des vues caméra';

  @override
  String get pluginChooseCameraView => 'Choisir une vue caméra';

  @override
  String get pluginCameraViewGone =>
      'Cette vue caméra n\'existe plus. Choisissez-en une autre.';

  @override
  String get pluginDragToReorder => 'Glisser pour réorganiser';

  @override
  String get pluginDuplicate => 'Dupliquer';

  @override
  String get pluginDone => 'Terminé';

  @override
  String get pluginRequired => 'Obligatoire';

  @override
  String get pluginStorage => 'Stockage';

  @override
  String get pluginStorageFiles => 'Fichiers du plugin';

  @override
  String get pluginStorageClearTitle => 'Effacer les fichiers du plugin ?';

  @override
  String get pluginStorageClearMessage =>
      'Ceci supprime les fichiers du plugin. Un plugin en cours d\'exécution redémarre sans eux.';

  @override
  String get pluginStorageReadError => 'Impossible de lire le stockage.';

  @override
  String get pluginStorageClearError => 'Impossible d\'effacer les fichiers.';

  @override
  String get pluginStorageNote =>
      'Fichiers que le plugin a téléchargés ou enregistrés sur ce kiosque. La désinstallation du plugin les supprime.';

  @override
  String get pluginAddPlugin => 'Ajouter un plugin';

  @override
  String get pluginInstallFromAGithubRepository =>
      'Installer depuis un dépôt GitHub';

  @override
  String get pluginMakeSureYouTrustThePluginSAuthorAnd =>
      'Assurez-vous de faire confiance à l\'auteur du plugin et à son code avant de l\'installer.';

  @override
  String get pluginPreview => 'Aperçu';

  @override
  String get pluginInstalledVersion => 'Version installée';

  @override
  String get pluginAuthor => 'Auteur';

  @override
  String get pluginLicense => 'Licence';

  @override
  String get pluginPluginsRunCodeInsideKioskSatelliteAndCanAccess =>
      'Les plugins exécutent du code à l\'intérieur de Kiosk Satellite et peuvent accéder aux données de l\'application et aux autorisations Android accordées. Un plugin défectueux ou malveillant peut exposer des informations privées ou empêcher l\'application de fonctionner. N\'installez que des plugins d\'auteurs auxquels vous faites confiance.';

  @override
  String get pluginThisPluginCanChangeAndroidSettingsThroughDeviceOwner =>
      'Ce plugin peut modifier des paramètres Android grâce à l\'accès propriétaire de l\'appareil de Kiosk Satellite.';

  @override
  String get pluginNewPluginsStartDisabledUpdatesPreserveTheEnabledState =>
      'Les nouveaux plugins démarrent désactivés. Les mises à jour préservent l\'état d\'activation et redémarrent automatiquement les plugins en cours d\'exécution.';

  @override
  String get pluginTrustAndUpdate => 'Faire confiance et mettre à jour';

  @override
  String get pluginTrustAndInstall => 'Faire confiance et installer';

  @override
  String get pluginInstallFromZip => 'Installer depuis un ZIP';

  @override
  String get pluginForDevelopersOnlyTestALocalBuild =>
      'Pour les développeurs uniquement : tester un build local';

  @override
  String get pluginPluginZip => 'ZIP du plugin';

  @override
  String get pluginPluginZipMustBeAtMost4Mb =>
      'Le ZIP du plugin doit faire 4 Mo maximum';

  @override
  String get pluginCouldNotReadTheSelectedZip =>
      'Impossible de lire le ZIP sélectionné';

  @override
  String get pluginBrowsePlugins => 'Parcourir les plugins';

  @override
  String get pluginFindPluginsMadeByTheCommunity =>
      'Trouver des plugins créés par la communauté';

  @override
  String get pluginSearchPlugins => 'Rechercher des plugins';

  @override
  String get pluginUpdate => 'Mettre à jour';

  @override
  String get pluginInstalled => 'Installé';

  @override
  String pluginNeedsAppVersion(String version) {
    return 'Nécessite Kiosk Satellite $version ou plus récent';
  }

  @override
  String get pluginStars => 'Étoiles';

  @override
  String get pluginDownloads => 'Téléchargements';

  @override
  String get pluginActiveInstalls => 'Installations actives';

  @override
  String get pluginNoPluginsMatchYourSearch =>
      'Aucun plugin ne correspond à votre recherche.';

  @override
  String get pluginCommunityPluginsHasNoPluginsYet =>
      'Plugins de la communauté ne contient encore aucun plugin.';

  @override
  String get pluginSubmitYourPlugin => 'Proposer votre plugin';

  @override
  String get pluginListYourPluginInCommunityPlugins =>
      'Ajoutez votre plugin à Plugins de la communauté.';

  @override
  String get pluginCouldNotReachCommunityPlugins =>
      'Impossible de joindre Plugins de la communauté. Vérifiez la connexion Internet.';

  @override
  String get pluginCouldNotLoadCommunityPlugins =>
      'Impossible de charger Plugins de la communauté. Réessayez plus tard.';

  @override
  String get pluginTurnOn => 'Activer';

  @override
  String get pluginTurnOnEnablePluginsToInstall =>
      'Activez « Activer les plugins » pour installer ce plugin.';

  @override
  String get pluginPreviousPage => 'Page précédente';

  @override
  String get pluginNextPage => 'Page suivante';

  @override
  String pluginPageOfPages(String page, String pages) {
    return 'Page $page sur $pages';
  }

  @override
  String get pluginSortBy => 'Trier par';

  @override
  String get pluginSortMostStars => 'Plus d\'étoiles';

  @override
  String get pluginSortRecentlyUpdated => 'Mis à jour récemment';

  @override
  String get pluginSortNewest => 'Plus récents';

  @override
  String get pluginSortName => 'Nom';

  @override
  String get pluginSortMostDownloads => 'Plus téléchargés';

  @override
  String get pluginPluginsPerPage => 'Plugins par page';

  @override
  String pluginCountPerPage(String count) {
    return '$count par page';
  }

  @override
  String pluginByAuthor(String author) {
    return 'par $author';
  }

  @override
  String get pluginListedChip => 'Répertorié dans Plugins de la communauté';

  @override
  String get pluginNotListedChip => 'Absent de Plugins de la communauté';

  @override
  String get pluginReleaseNotes => 'Notes de version';

  @override
  String get pluginNoCodeNotice =>
      'Ce plugin ne contient aucun code et n\'exécute rien par lui-même. Il ajoute seulement des fichiers à Kiosk Satellite, comme des habillages et des cartes de tableau de bord.';

  @override
  String get pluginCharts => 'Graphiques';

  @override
  String get pluginReadings => 'Relevés';

  @override
  String get pluginWaitingForSamples => 'En attente d\'échantillons';

  @override
  String get pluginLatest => 'Dernier';

  @override
  String get pluginSelected => 'Sélectionné';

  @override
  String get pluginNoDataYet => 'Pas encore de données';

  @override
  String get pluginTapOrDragToInspectSamplesDoubleTapTo =>
      'Appuyez ou faites glisser pour inspecter les échantillons. Appuyez deux fois pour suivre le plus récent.';

  @override
  String get pluginNoData => 'Aucune donnée';

  @override
  String get pluginOn => 'Activé';

  @override
  String get pluginEmpty => 'Vide';

  @override
  String get pluginChartKeyboardHelp =>
      'Utilisez les touches fléchées pour inspecter les échantillons et Fin pour le plus récent.';

  @override
  String get pluginErrorAssetPath => 'Chemin de ressource invalide';

  @override
  String get pluginErrorAssetMissing =>
      'La ressource est manquante ou hors de son paquet';

  @override
  String get pluginErrorAssetSymlink =>
      'Le dossier de ressource ne peut pas être un lien symbolique';

  @override
  String get pluginErrorAssetSymlinks =>
      'Les dossiers de ressources ne peuvent pas être des liens symboliques';

  @override
  String get pluginErrorAssetsIntegrity =>
      'Les ressources installées ont échoué à leur vérification d\'intégrité';

  @override
  String get pluginErrorAssetIntegrity =>
      'La ressource installée a échoué à sa vérification d\'intégrité';

  @override
  String get pluginErrorManifestMismatch =>
      'Le manifeste du paquet ne correspond pas au manifeste de la version examinée';

  @override
  String get pluginErrorStagingExists =>
      'Le dossier de préparation existe déjà';

  @override
  String get pluginErrorCreateDirectory =>
      'Impossible de créer le dossier du plugin';

  @override
  String get pluginErrorFileCount =>
      '512 fichiers de paquet maximum sont pris en charge';

  @override
  String get pluginErrorProtectFile =>
      'Impossible de protéger le fichier du plugin';

  @override
  String get pluginErrorExpandedSize => 'Le plugin décompressé dépasse 4 Mo';

  @override
  String get pluginErrorManifestSize => 'Le manifeste dépasse 32 Ko';

  @override
  String get pluginErrorRequiredFiles =>
      'Le paquet nécessite kiosk-satellite-plugin.json, plugin.jar et LICENSE';

  @override
  String get pluginErrorNativeCapability =>
      'Les bibliothèques natives nécessitent la fonctionnalité native';

  @override
  String get pluginErrorNativeElf => 'Bibliothèque native ELF invalide';

  @override
  String get pluginErrorNativeAbi =>
      'L\'ABI de la bibliothèque native ne correspond pas à son dossier';

  @override
  String get pluginErrorDexOnly =>
      'plugin.jar ne doit contenir que des fichiers DEX';

  @override
  String get pluginErrorDexHeader => 'En-tête DEX invalide';

  @override
  String get pluginErrorDexSize => 'Le fichier DEX décompressé dépasse 4 Mo';

  @override
  String get pluginErrorDexEmpty => 'Fichier DEX vide';

  @override
  String get pluginErrorDexMissing =>
      'plugin.jar ne contient pas de classes.dex';

  @override
  String pluginErrorZipEntry(String name) {
    return 'Entrée ZIP inattendue ou en double : $name';
  }

  @override
  String get pluginErrorRepositoryMismatch =>
      'La version du dépôt appartient à un plugin différent.';

  @override
  String get pluginErrorRepositoryUrl =>
      'Saisissez une URL publique https://github.com/owner/repository';

  @override
  String get pluginErrorRepositoryPath =>
      'Utilisez l\'URL du dépôt sans chemin de fichier ou de branche';

  @override
  String get pluginErrorDownloadOutsideGithub =>
      'Le téléchargement du plugin a été redirigé hors de GitHub';

  @override
  String get pluginErrorInvalidRedirect => 'Redirection GitHub invalide';

  @override
  String get pluginErrorRepositoryNotFound =>
      'Dépôt public, version stable, kiosk-satellite-plugin.json, README.md ou ressource de version introuvable.';

  @override
  String get pluginErrorGithubLimited =>
      'GitHub a refusé la requête ou sa limite de requêtes a été atteinte. Réessayez plus tard.';

  @override
  String get pluginErrorRepositorySize =>
      'Le fichier du dépôt dépasse la limite de taille';

  @override
  String get pluginErrorTooManyRedirects => 'Trop de redirections GitHub';

  @override
  String get pluginErrorStableRelease =>
      'GitHub n\'a pas renvoyé de version stable publiée';

  @override
  String get pluginErrorReleaseTag => 'Étiquette de version invalide';

  @override
  String get pluginErrorManifestFile =>
      'Manifeste kiosk-satellite-plugin.json invalide';

  @override
  String get pluginErrorIdVersion =>
      'Identifiant ou version de plugin invalide';

  @override
  String get pluginErrorChecksumFilename =>
      'Somme de contrôle ou nom de fichier de version invalide';

  @override
  String get pluginErrorGithubDigest =>
      'La somme de contrôle de la version doit correspondre à l\'empreinte SHA-256 de la ressource GitHub';

  @override
  String get pluginErrorTrustAuthor =>
      'Confirmez que vous faites confiance à l\'auteur du plugin';

  @override
  String get pluginErrorPreviewExpired =>
      'Cet aperçu a expiré. Prévisualisez à nouveau le dépôt avant d\'installer.';

  @override
  String get pluginErrorReviewedChecksum =>
      'Le SHA-256 du paquet ne correspond pas à la version examinée';

  @override
  String get pluginErrorNotInstalled => 'Le plugin n\'est pas installé';

  @override
  String get pluginErrorUpdateZip =>
      'Ce plugin a été installé depuis un ZIP. Utilisez Installer depuis ZIP pour le mettre à jour.';

  @override
  String get pluginErrorAndroidOnly =>
      'Les plugins sont disponibles sous Android.';

  @override
  String pluginErrorGithubRequest(String status) {
    return 'La requête GitHub a échoué ($status)';
  }

  @override
  String pluginErrorReleaseAsset(String name) {
    return 'La version doit avoir exactement une ressource $name envoyée';
  }

  @override
  String pluginErrorAssetPublisher(String name) {
    return 'La ressource de version $name doit être publiée par GitHub Actions. Les fichiers envoyés manuellement ne sont pas pris en charge.';
  }

  @override
  String pluginErrorAssetSize(String name) {
    return 'La ressource de version $name dépasse la limite de taille ou est vide';
  }

  @override
  String pluginErrorAssetUrl(String name) {
    return 'URL de version invalide pour $name';
  }

  @override
  String get pluginErrorNativeLibrary =>
      'Le plugin n\'a pas de bibliothèque native pour l\'ABI de cet appareil';

  @override
  String get pluginErrorCallbackTimeout =>
      'Le rappel du plugin a expiré. Redémarrez Kiosk si le plugin a laissé un travail en cours.';

  @override
  String get pluginErrorEnableFirst => 'Activez d\'abord le plugin';

  @override
  String get pluginErrorSaveState =>
      'Impossible d\'enregistrer l\'état du plugin';

  @override
  String get pluginErrorPackageHash => 'Empreinte du paquet installé invalide';

  @override
  String get pluginErrorChecksum => 'Le SHA-256 du paquet ne correspond pas';

  @override
  String get pluginErrorDifferentRepository =>
      'Cet identifiant de plugin appartient à un autre dépôt. Désinstallez-le avant de changer de source.';

  @override
  String get pluginErrorRestartReplace =>
      'Ce plugin ne s\'est pas arrêté proprement. Redémarrez Kiosk Satellite avant de le remplacer.';

  @override
  String get pluginErrorAlreadyInstalled => 'Ce paquet est déjà installé';

  @override
  String get pluginErrorLoadedIntegrity =>
      'Le paquet précédemment chargé a échoué à sa vérification d\'intégrité. Redémarrez Kiosk Satellite avant de le réinstaller.';

  @override
  String get pluginErrorRemovePackage =>
      'Impossible de supprimer le paquet inutilisé';

  @override
  String get pluginErrorInstallPackage =>
      'Impossible d\'installer le paquet du plugin';

  @override
  String get pluginErrorUpdateCanceled =>
      'Mise à jour annulée car le plugin ne s\'est pas arrêté proprement. Redémarrez Kiosk Satellite avant de réessayer.';

  @override
  String get pluginErrorVersionRetained =>
      'La version précédente a été conservée.';

  @override
  String get pluginErrorRetainedDisabled =>
      'La version précédente a été conservée mais est désactivée. Redémarrez Kiosk Satellite avant de l\'activer.';

  @override
  String get pluginErrorVersionRunning =>
      'La version précédente est de nouveau en cours d\'exécution.';

  @override
  String get pluginErrorEnablePlugins => 'Activez d\'abord Plugins';

  @override
  String get pluginErrorRestartEnable =>
      'Ce plugin ne s\'est pas arrêté proprement. Redémarrez Kiosk Satellite avant de l\'activer.';

  @override
  String get pluginErrorInstalledIntegrity =>
      'Le plugin installé a échoué à sa vérification d\'intégrité. Réinstallez-le.';

  @override
  String get pluginErrorAndroidOld => 'La version d\'Android est trop ancienne';

  @override
  String get pluginErrorNeedsScreen => 'Ce plugin a besoin d\'un écran';

  @override
  String get pluginErrorNativeIntegrity =>
      'Les bibliothèques natives installées ont échoué à leur vérification d\'intégrité';

  @override
  String get pluginErrorNativeFileIntegrity =>
      'La bibliothèque native installée a échoué à sa vérification d\'intégrité';

  @override
  String pluginErrorReadInstalled(String error) {
    return 'Impossible de lire le plugin installé : $error';
  }

  @override
  String pluginErrorPreviousRestart(String error) {
    return 'La version précédente n\'a pas pu redémarrer : $error';
  }

  @override
  String pluginErrorUpdateFailed(String error, String recovery) {
    return 'Échec de la mise à jour du plugin : $error. $recovery';
  }

  @override
  String get pluginShizuku13OrLaterIsRequiredTapForSetup =>
      'Shizuku 13 ou une version ultérieure est requis. Appuyez pour les instructions de configuration.';

  @override
  String get pluginStartShizukuOnThisDeviceTapForSetupInstructions =>
      'Démarrez Shizuku sur cet appareil. Appuyez pour les instructions de configuration.';

  @override
  String get pluginShizukuGrantsKioskSatelliteShellOrRootAccessInstalled =>
      'Shizuku accorde à Kiosk Satellite un accès shell ou root. Les plugins installés s\'exécutent à l\'intérieur de KS, n\'accordez donc l\'accès que si vous leur faites confiance.';

  @override
  String get pluginSetUp => 'Configurer';

  @override
  String get pluginGrantAccess => 'Accorder l\'accès';

  @override
  String get pluginApproveThePermissionRequestOnTheKiosk =>
      'Approuvez la demande d\'autorisation sur le kiosque.';

  @override
  String get pluginErrorInvalidId => 'Identifiant de plugin invalide';

  @override
  String get pluginErrorInvalidVersion => 'Version invalide';

  @override
  String get pluginErrorEntryClass => 'Classe d\'entrée invalide';

  @override
  String get pluginErrorManifestSchema =>
      'Schéma de manifeste non pris en charge';

  @override
  String get pluginErrorSdkVersion =>
      'Ce plugin nécessite une version de SDK différente';

  @override
  String get pluginErrorMinimumSdk =>
      'Le SDK Android minimal doit être d\'au moins 24';

  @override
  String get pluginErrorCapability =>
      'Fonctionnalité de plugin non prise en charge';

  @override
  String get pluginErrorTooManySettings => 'Trop de paramètres ou de commandes';

  @override
  String get pluginErrorSettingKey => 'Clé de paramètre invalide ou en double';

  @override
  String get pluginErrorGroupsArray =>
      'Les groupes d\'affichage doivent être un tableau';

  @override
  String get pluginErrorTooManyGroups => 'Trop de groupes d\'affichage';

  @override
  String get pluginErrorUniqueGroups =>
      'Les groupes d\'affichage doivent nommer des groupes de paramètres uniques';

  @override
  String get pluginErrorGroupReferences => 'Trop de références de groupe';

  @override
  String get pluginErrorDuplicateReference =>
      'Référence de groupe invalide ou en double';

  @override
  String get pluginErrorCommandId =>
      'Identifiant de commande invalide ou en double';

  @override
  String get pluginErrorUnknownSetting => 'Paramètre de plugin inconnu';

  @override
  String get pluginErrorTextLength =>
      'Les paramètres de texte ne doivent pas dépasser 512 caractères';

  @override
  String get pluginErrorEntityId =>
      'Un identifiant d\'entité Home Assistant était attendu';

  @override
  String get pluginErrorBoolean => 'Un paramètre booléen était attendu';

  @override
  String get pluginErrorColor => 'Une couleur hexadécimale RVB était attendue';

  @override
  String get pluginErrorNumber => 'Un paramètre numérique était attendu';

  @override
  String get pluginErrorRange => 'Le paramètre numérique est hors de sa plage';

  @override
  String get pluginErrorStep =>
      'Le paramètre numérique ne correspond pas à son incrément';

  @override
  String get pluginErrorSelection => 'Paramètre de sélection invalide';

  @override
  String get pluginErrorSelectionOption => 'Option de sélection inconnue';

  @override
  String get pluginErrorSettingType => 'Type de paramètre non pris en charge';

  @override
  String get pluginErrorInvalidManifest => 'Manifeste de plugin invalide';

  @override
  String pluginErrorAndroidApi(String version) {
    return 'Le plugin nécessite l\'API Android $version';
  }

  @override
  String pluginErrorAppVersion(String required, String current) {
    return 'Le plugin nécessite Kiosk Satellite $required ou plus récent. Ce kiosque exécute $current.';
  }

  @override
  String pluginErrorInvalidField(String field) {
    return '$field invalide';
  }

  @override
  String get pluginErrorTooManyTriggers => 'Trop de déclencheurs';

  @override
  String get pluginErrorTriggerId =>
      'Identifiant de déclencheur invalide ou en double';

  @override
  String get pluginErrorListSetting => 'Paramètre de liste invalide';

  @override
  String get pluginErrorSettingCondition => 'Condition de paramètre invalide';

  @override
  String get pluginErrorIcon => 'Un nom d\'icône MDI était attendu';

  @override
  String get pluginErrorDashboard =>
      'Un chemin de tableau de bord était attendu';

  @override
  String get pluginErrorCameraView =>
      'Un identifiant de vue caméra était attendu';

  @override
  String get pluginErrorListValue => 'Un paramètre de liste était attendu';

  @override
  String get pluginErrorListCount =>
      'La liste contient trop ou trop peu d\'éléments';

  @override
  String get pluginErrorRequiredField =>
      'Remplissez tous les champs obligatoires';

  @override
  String get pluginErrorListSize =>
      'Les paramètres de liste ne doivent pas dépasser 32 Ko';

  @override
  String get remoteDisableTitle => 'Désactiver la gestion à distance ?';

  @override
  String get remoteDisableHelp =>
      'ATTENTION : vous ne pourrez plus accéder à cette page. Pour la réactiver, utilisez l\'appareil ou l\'interrupteur Gestion à distance dans Home Assistant.';

  @override
  String get remoteDisableConfirm => 'Désactiver';

  @override
  String get remoteCopyHelp => 'Sélectionnez la clé et copiez-la manuellement.';

  @override
  String get remoteSaveSettingFailed =>
      'Impossible d\'enregistrer ce paramètre. Réessayez.';

  @override
  String get remoteReconnecting => 'Reconnexion…';

  @override
  String remoteConnectionLost(String name) {
    return 'La connexion à $name a été perdue. Cette page reprend d\'elle-même une fois la connexion rétablie.';
  }

  @override
  String get remoteConnectionLostUnnamed =>
      'La connexion au kiosque a été perdue. Cette page reprend d\'elle-même une fois la connexion rétablie.';

  @override
  String get remoteReloadPage => 'Recharger la page';

  @override
  String get remoteUpdated => 'Kiosk Satellite a été mis à jour';

  @override
  String remoteUpdatedHelp(String version, String build, String seconds) {
    return 'L\'appareil exécute maintenant la version $version$build. Cette page appartient à la version précédente et se rechargera dans $seconds s.';
  }

  @override
  String remoteBuild(String build) {
    return ' (build $build)';
  }

  @override
  String get remoteReloadNow => 'Recharger maintenant';

  @override
  String get remoteLogin => 'Se connecter';

  @override
  String get remoteInvalidPassword => 'Mot de passe invalide';

  @override
  String get remoteLoginThrottled =>
      'Trop de tentatives. Attendez 5 minutes et réessayez.';

  @override
  String get deviceScreenOffPermission =>
      'Éteindre l\'écran nécessite une autorisation unique. La tablette affiche maintenant l\'écran d\'autorisation « administrateur de l\'appareil ». Accordez-la depuis la tablette, puis réessayez.';

  @override
  String get deviceAdminInactive =>
      'L\'autorisation administrateur de l\'appareil n\'est pas active.';

  @override
  String get deviceRestartOverlay =>
      'Redémarrer nécessite l\'autorisation « Affichage par-dessus d\'autres applications », sinon l\'application ne peut pas revenir d\'elle-même. L\'écran d\'autorisation s\'ouvre sur l\'appareil ; accordez l\'autorisation là-bas et réessayez.';

  @override
  String get deviceRebootPermission =>
      'Redémarrer l\'appareil nécessite que Kiosk Satellite soit provisionné comme propriétaire de l\'appareil ou dispose d\'une connexion Shizuku accordée.';

  @override
  String get deviceRestartAndroidOnly =>
      'Le redémarrage n\'est disponible que sous Android.';

  @override
  String get deviceRestartShizukuRefused => 'Shizuku a refusé le redémarrage';

  @override
  String deviceRestartFailed(String error) {
    return 'Échec du redémarrage : $error';
  }

  @override
  String get overviewAttention => 'Nécessite votre attention';

  @override
  String get overviewUpdate => 'Mettre à jour';

  @override
  String overviewInvitation(String name) {
    return '$name souhaite diriger ce kiosque';
  }

  @override
  String get overviewOutdatedOne => '1 suiveur exécute une autre version';

  @override
  String overviewOutdatedMany(String count) {
    return '$count suiveurs exécutent une autre version';
  }

  @override
  String overviewSyncWaiting(String names, String version) {
    return '$names. La synchronisation attend la version $version.';
  }

  @override
  String get overviewThisRelease => 'cette version';

  @override
  String get overviewUpdateAvailable => 'Mise à jour disponible';

  @override
  String overviewInstallHelp(String version) {
    return 'Kiosk Satellite $version est prêt à être installé. L\'installation est confirmée sur l\'écran de la tablette.';
  }

  @override
  String overviewInstallSilentHelp(String version) {
    return 'Kiosk Satellite $version est prêt à être installé. Il s\'installe sans confirmation sur l\'appareil.';
  }

  @override
  String overviewInstallHeadlessHelp(String version) {
    return 'Kiosk Satellite $version est prêt à être installé. Cet appareil n\'a pas d\'écran pour le confirmer : faites de Kiosk Satellite le propriétaire de l\'appareil, utilisez Shizuku ou installez-le par adb.';
  }

  @override
  String get overviewHaSetup => 'Home Assistant non configuré';

  @override
  String get overviewHaSetupHelp =>
      'Connectez le kiosque à Home Assistant pour charger un tableau de bord.';

  @override
  String get overviewSetUp => 'Configurer';

  @override
  String get overviewHaNotValidated => 'Home Assistant non validé';

  @override
  String get overviewHaNotValidatedHelp =>
      'L\'URL et le jeton n\'ont pas passé de vérification de connexion lors de cette exécution. Le kiosque réessaie toutes les 30 secondes.';

  @override
  String get overviewOpenSetup => 'Ouvrir la configuration';

  @override
  String get overviewWakeStopped =>
      'La détection du mot de réveil s\'est arrêtée';

  @override
  String get overviewWakeReleased => 'Le moteur a été libéré.';

  @override
  String get overviewOpenVoice => 'Ouvrir Voice Satellite';

  @override
  String get overviewOpenService => 'Ouvrir le service';

  @override
  String overviewPermissionMissing(String permission) {
    return 'Autorisation manquante : $permission';
  }

  @override
  String get overviewSystemUpdate => 'Mise à jour du système disponible';

  @override
  String overviewPluginUpdate(String name) {
    return 'Mise à jour de $name disponible';
  }

  @override
  String overviewPluginUpdateHelp(String version) {
    return 'La version $version est prête à être vérifiée et installée.';
  }

  @override
  String overviewSystemImageUpdateHelp(String version) {
    return 'La version $version de l\'image système est prête à être installée. L\'appareil redémarre deux fois pour l\'installer.';
  }

  @override
  String get overviewQuick => 'Contrôles rapides';

  @override
  String get overviewReload => 'Recharger la page';

  @override
  String get overviewScreenOn => 'Écran allumé';

  @override
  String get overviewScreenOff => 'Écran éteint';

  @override
  String get overviewSaverStart => 'Démarrer l\'économiseur d\'écran';

  @override
  String get overviewSaverStop => 'Fermer l\'économiseur d\'écran';

  @override
  String get overviewCameraShow => 'Afficher la vue caméra';

  @override
  String get overviewCameraHide => 'Fermer la vue caméra';

  @override
  String get overviewSaverPostpone => 'Reporter l\'économiseur d\'écran';

  @override
  String get overviewDnd => 'Ne pas déranger';

  @override
  String get overviewDndOn => 'Ne pas déranger activé';

  @override
  String get overviewSnapshot => 'Prendre un instantané';

  @override
  String get overviewCheckUpdates => 'Vérifier les mises à jour';

  @override
  String get overviewRestartApp => 'Redémarrer l\'application';

  @override
  String get overviewRestartDevice => 'Redémarrer l\'appareil';

  @override
  String get overviewExit => 'Quitter l\'application';

  @override
  String get overviewBrightness => 'Luminosité';

  @override
  String get overviewVolume => 'Volume principal';

  @override
  String get overviewBrightnessGrant =>
      'La luminosité utilise une solution de secours au niveau de l\'application. Accordez « Modifier les paramètres système » pour que le curseur contrôle la luminosité réelle de l\'écran.';

  @override
  String get overviewRestartQuestion =>
      'Redémarrer cet appareil ? Kiosk Satellite revient automatiquement au démarrage.';

  @override
  String get overviewRestart => 'Redémarrer';

  @override
  String get overviewNoSnapshot => 'Aucun instantané reçu.';

  @override
  String get overviewSnapshotTitle => 'Instantané caméra';

  @override
  String get overviewUpdateCheckFailed =>
      'Échec de la vérification des mises à jour. L\'appareil peut-il joindre GitHub ?';

  @override
  String get overviewLatest => 'Vous êtes sur la dernière version.';

  @override
  String overviewVersionAvailable(String version) {
    return 'La version $version est disponible';
  }

  @override
  String get overviewInstallAttention =>
      'Installez-la depuis Nécessite votre attention.';

  @override
  String get overviewNoViewsWithCameras =>
      'Aucune vue caméra n\'a encore de caméras. Ajoutez d\'abord des caméras à une vue dans Caméras.';

  @override
  String get overviewShowViewFailed => 'Impossible d\'afficher la vue';

  @override
  String get overviewAppVersion => 'Version de l\'application';

  @override
  String get overviewNotSetup => 'Non configuré';

  @override
  String get overviewNotValidated => 'Non validé';

  @override
  String get overviewCheckingFilter => 'Vérification du filtre...';

  @override
  String get overviewValidated => 'Validé';

  @override
  String get overviewFilterUnavailable => 'État du filtre indisponible';

  @override
  String get overviewUnfiltered => 'Mises à jour non filtrées';

  @override
  String get overviewWatchingOne => 'Surveille 1 entité';

  @override
  String overviewWatchingMany(String count) {
    return 'Surveille $count entités';
  }

  @override
  String overviewFilterDisabled(String count) {
    return 'Filtrage désactivé, la vue utilise $count entités';
  }

  @override
  String get overviewWakeOff => 'Détection du mot de réveil désactivée';

  @override
  String overviewListeningFor(String words) {
    return 'À l\'écoute de $words';
  }

  @override
  String get overviewListening => 'En écoute';

  @override
  String get overviewNotListening => 'N\'écoute pas';

  @override
  String get overviewEntitiesProxy => 'Entités et proxy BT';

  @override
  String get overviewEntitiesOnly => 'Entités uniquement';

  @override
  String get overviewProxyOnly => 'Proxy BT uniquement';

  @override
  String get overviewWaitingHA => 'En attente de Home Assistant';

  @override
  String get overviewNotRunning => 'À l\'arrêt';

  @override
  String get overviewRunningOne => 'En fonctionnement - 1 fonctionnalité';

  @override
  String overviewRunningMany(String count) {
    return 'En fonctionnement - $count fonctionnalités';
  }

  @override
  String overviewDownloading(String version) {
    return 'Téléchargement : $version';
  }

  @override
  String overviewNewVersion(String version) {
    return 'Nouvelle version : $version';
  }

  @override
  String overviewCurrentVersion(String version) {
    return 'À jour : $version';
  }

  @override
  String get overviewCurrent => 'À jour';

  @override
  String overviewPluginAttribution(String name) {
    return 'plugin $name';
  }

  @override
  String get overviewMuted => 'coupé';

  @override
  String get overviewBrowser => 'navigateur';

  @override
  String get overviewWakeWaiting =>
      'En attente de Voice Satellite. Le moteur et les mots de réveil sont configurés par l\'intégration une fois que cet appareil ouvre son tableau de bord.';

  @override
  String get overviewWakeDisabled =>
      'La détection du mot de réveil est désactivée. Activez-la pour hériter des modèles de Voice Satellite.';

  @override
  String get overviewMicBlocked =>
      'Microphone bloqué. Android ne redemandera pas l\'autorisation : autorisez-le dans les paramètres de l\'application, puis réessayez.';

  @override
  String get overviewMicDeclined =>
      'Microphone refusé. La détection du mot de réveil en a besoin ; réessayez pour qu\'il soit redemandé.';

  @override
  String get overviewMicLost =>
      'Le microphone a cessé de fonctionner. Réessayez, ou rechargez la page.';

  @override
  String get overviewModelsUnavailable =>
      'Impossible de télécharger les modèles depuis Home Assistant. Réessayez une fois qu\'il est joignable.';

  @override
  String get overviewCrashed =>
      'Le détecteur a planté à répétition sur cet appareil, il a donc été arrêté. Voice Satellite écoute désormais dans le navigateur. Réessayez, ou redémarrez l\'application.';

  @override
  String get overviewWakeFailed =>
      'Le moteur de mot de réveil n\'a pas pu démarrer. Réessayez, ou rechargez la page.';

  @override
  String overviewNativeUnavailable(String engine) {
    return 'Aucun moteur d\'exécution natif pour $engine. Voice Satellite conserve la détection dans le navigateur.';
  }

  @override
  String get overviewNativeListening => 'Écoute native';

  @override
  String get overviewSuspended => 'Prêt (suspendu pendant une session vocale)';

  @override
  String get overviewCpu => 'CPU';

  @override
  String get overviewMemory => 'RAM';

  @override
  String get overviewTemperature => 'Temp.';

  @override
  String overviewMemoryFree(String amount) {
    return '$amount Go libres';
  }

  @override
  String overviewMetricPercent(String value) {
    return '$value %';
  }

  @override
  String overviewMetricDegrees(String value) {
    return '$value °C';
  }

  @override
  String get overviewShowingCustomPages => 'Affiche des pages personnalisées';

  @override
  String get overviewHeadlessMode => 'Mode sans écran';

  @override
  String get overviewConnecting => 'Connexion';

  @override
  String get overviewNoScreenshot => 'Aucune capture d\'écran';

  @override
  String get overviewStill => 'Fixe';

  @override
  String get overviewLive => 'En direct';

  @override
  String get overviewFullSize => 'Taille réelle';

  @override
  String get overviewLiveInterval => 'En direct, toutes les 5 secondes';

  @override
  String overviewTaken(String age) {
    return 'Prise $age';
  }

  @override
  String overviewCameraViewNamed(String name) {
    return 'Vue caméra : $name';
  }

  @override
  String get overviewCameraView => 'Vue caméra';

  @override
  String get overviewScreenOffState => 'L\'écran est éteint';

  @override
  String get overviewGoView => 'Aller à la vue';

  @override
  String get screensaverNoPhotos =>
      'Aucune photo sélectionnée. Choisissez-en dans les Paramètres.';

  @override
  String get screensaverNoFolder =>
      'Aucun dossier sélectionné. Choisissez-en un dans les Paramètres.';

  @override
  String screensaverFolderEmpty(String folder) {
    return 'Aucune photo ni vidéo dans $folder';
  }

  @override
  String screensaverFolderUnreadable(String folder) {
    return 'Impossible de lire $folder. L\'autorisation d\'accès aux médias est-elle accordée ?';
  }

  @override
  String get screensaverReadPhotosFailed => 'Impossible de lire les photos.';

  @override
  String get screensaverImmichNotReady =>
      'Immich n\'est pas connecté. Validez-le dans les Paramètres.';

  @override
  String get screensaverNoMediaMatch =>
      'Aucun média ne correspond à la source et aux filtres.';

  @override
  String get screensaverNoMediaSource =>
      'Aucun média dans la source sélectionnée.';

  @override
  String get screensaverImmichUnreachable =>
      'Impossible de joindre le serveur Immich.';

  @override
  String screensaverRetryNotice(String error) {
    return '$error Nouvelle tentative automatique.';
  }

  @override
  String get screensaverVideosTooLarge =>
      'Toutes les vidéos de cette liste de lecture sont trop volumineuses pour être lues sur cet appareil.';

  @override
  String get screensaverUrlNotSet =>
      'Aucune URL d\'image définie. Ajoutez-en une dans les Paramètres.';

  @override
  String get screensaverUrlLoadFailed => 'Impossible de charger l\'image.';

  @override
  String get settingKioskAllowAlarmsTitle => 'Alarmes';

  @override
  String get settingKioskAllowAlarmsDescription =>
      'Régler et gérer les alarmes depuis le menu du kiosque.';

  @override
  String get settingScreensaverClockAlarmTakeoverTitle =>
      'Laisser les alarmes prendre le relais';

  @override
  String get settingScreensaverClockAlarmTakeoverDescription =>
      'Une alarme qui sonne s\'affiche sur cet économiseur d\'écran, dans son style, au lieu de son propre écran.';

  @override
  String get settingScreensaverWeatherAlarmTakeoverTitle =>
      'Laisser les alarmes prendre le relais';

  @override
  String get settingScreensaverWeatherAlarmTakeoverDescription =>
      'Une alarme qui sonne s\'affiche sur cet économiseur d\'écran, dans son style, au lieu de son propre écran.';

  @override
  String get settingAlarmsVolumeTitle => 'Volume des alarmes';

  @override
  String get settingAlarmsVolumeDescription =>
      'Volume des alarmes, indépendamment du volume multimédia.';

  @override
  String get settingAlarmsToneTitle => 'Sonnerie d\'alarme';

  @override
  String get settingAlarmsToneDescription => 'Jouée au volume des alarmes.';

  @override
  String get settingAlarmsMusicTitle => 'Musique d\'alarme';

  @override
  String get settingAlarmsMusicDescription =>
      'Se joue à la place de la sonnerie. Si la musique ne peut pas être lue, la sonnerie retentit.';

  @override
  String get settingAlarmsSnoozeMinutesTitle => 'Durée du report';

  @override
  String get settingAlarmsSnoozeMinutesDescription =>
      'Durée pendant laquelle Reporter retarde une alarme.';

  @override
  String get settingAlarmsSilenceAfterMinutesTitle => 'Silence après';

  @override
  String get settingAlarmsSilenceAfterMinutesDescription =>
      'Une alarme que personne n\'arrête se tait après cette durée.';

  @override
  String get settingAlarmsSunriseMinutesTitle => 'Durée du lever du soleil';

  @override
  String get settingAlarmsSunriseMinutesDescription =>
      'Le temps que met l\'écran à s\'éclaircir avant une alarme avec lever du soleil.';

  @override
  String get settingAlarmsSkipMinutesTitle => 'Bouton Passer';

  @override
  String get settingAlarmsSkipMinutesDescription =>
      'Combien de temps avant une alarme les économiseurs d\'écran Horloge et Ambiance météo affichent un bouton pour la passer.';

  @override
  String get alarmsOption5Minutes => '5 minutes';

  @override
  String get alarmsOption10Minutes => '10 minutes';

  @override
  String get alarmsOption15Minutes => '15 minutes';

  @override
  String get alarmsOption20Minutes => '20 minutes';

  @override
  String get alarmsOption25Minutes => '25 minutes';

  @override
  String get alarmsOption30Minutes => '30 minutes';

  @override
  String get alarmsOption60Minutes => '60 minutes';

  @override
  String get alarmsOptionOff => 'Désactivé';

  @override
  String get settingsMenuAlarms => 'Alarmes';

  @override
  String get settingsMenuAlarmsSummary =>
      'Alarmes, sonnerie, report, lever du soleil';

  @override
  String get settingAlarmsEaseInTitle => 'Augmenter le volume progressivement';

  @override
  String get settingAlarmsEaseInDescription =>
      'Commencer doucement et monter jusqu\'au volume de l\'alarme.';

  @override
  String get settingAlarmsEaseInSecondsTitle => 'Durée de la montée';

  @override
  String get settingAlarmsEaseInSecondsDescription =>
      'Le temps que met une alarme pour atteindre son plein volume.';

  @override
  String get settingAlarmsTtsEngineTitle => 'Moteur de synthèse vocale';

  @override
  String get settingAlarmsTtsEngineDescription =>
      'L\'entité de synthèse vocale de Home Assistant qui prononce les alarmes.';

  @override
  String get settingAlarmsTtsLanguageTitle => 'Langue';

  @override
  String get settingAlarmsTtsLanguageDescription =>
      'La langue dans laquelle les alarmes sont prononcées.';

  @override
  String get settingAlarmsTtsVoiceTitle => 'Voix';

  @override
  String get settingAlarmsTtsVoiceDescription =>
      'La voix qui prononce les alarmes.';

  @override
  String get settingLauncherEnabledTitle =>
      'Activer le lanceur d\'applications';

  @override
  String get settingLauncherEnabledDescription =>
      'Ouvrir un ensemble choisi d\'applications installées depuis le kiosque.';

  @override
  String get settingLauncherAppsDescription =>
      'Les applications que le lanceur propose.';

  @override
  String get settingLauncherAutoReturnTitle => 'Retour automatique';

  @override
  String get settingLauncherAutoReturnDescription =>
      'Revenir au kiosque une fois que l\'autre application est restée inutilisée un moment.';

  @override
  String get settingLauncherAutoReturnSecondsTitle => 'Retour après (secondes)';

  @override
  String get settingLauncherAutoReturnSecondsDescription =>
      'Durée sans interaction dans l\'autre application avant que le kiosque revienne.';

  @override
  String get settingLauncherAutoReturnHoldTitle =>
      'Attendre pendant la lecture et les appels';

  @override
  String get settingLauncherAutoReturnHoldDescription =>
      'Ne pas revenir pendant une vidéo, de la musique ou un appel.';

  @override
  String get launcherOverlayHeld =>
      'Kiosk Satellite peut se remettre lui-même au premier plan et détecter les appuis dans l\'autre application.';

  @override
  String get launcherOverlayMissing =>
      'Sans cela, le kiosque ne peut pas revenir de lui-même, et les appuis dans l\'autre application passent inaperçus.';

  @override
  String get launcherOverlayRemote =>
      'Sans cela, le kiosque ne peut pas revenir de lui-même, et les appuis dans l\'autre application passent inaperçus. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String get launcherBatteryMissing =>
      'Android peut mettre l\'application en pause derrière l\'autre, et une minuterie en pause ne ramène jamais le kiosque.';

  @override
  String get launcherBatteryRemote =>
      'Android peut mettre l\'application en pause derrière l\'autre, et une minuterie en pause ne ramène jamais le kiosque. La boîte de dialogue d\'autorisation apparaît sur la tablette.';

  @override
  String get launcherNotificationAccessHeld =>
      'Le kiosque ne revient pas tant qu\'une autre application lit une vidéo ou de la musique.';

  @override
  String get launcherNotificationAccessMissing =>
      'Sans cela, le kiosque ne peut pas savoir si une vidéo ou de la musique est en lecture et revient quand même.';

  @override
  String get launcherNotificationAccessRemote =>
      'Sans cela, le kiosque ne peut pas savoir si une vidéo ou de la musique est en lecture et revient quand même. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String get launcherPermissionsSearch =>
      'Les autorisations dont Retour automatique a besoin.';

  @override
  String get settingCalendarDefaultViewTitle => 'Vue par défaut';

  @override
  String get settingCalendarDefaultViewDescription =>
      'La vue à l\'ouverture du calendrier.';

  @override
  String get settingCalendarWeekStartTitle => 'La semaine commence le';

  @override
  String get settingCalendarWeekStartAppLanguageDescription =>
      'Suit la langue de l\'application, sauf choix contraire.';

  @override
  String get settingCalendarWeatherEntityTitle => 'Météo';

  @override
  String get settingCalendarWeatherEntityDescription =>
      'Ajoute la prévision à chaque jour.';

  @override
  String get settingCalendarAllowEditTitle =>
      'Autoriser l’ajout et la modification d’événements';

  @override
  String get settingCalendarAllowEditDescription =>
      'Ajoute Nouvel événement et Modifier au calendrier.';

  @override
  String get settingCalendarAllowDeleteTitle =>
      'Autoriser la suppression d’événements';

  @override
  String get settingCalendarAllowDeleteDescription =>
      'Ajoute Supprimer à chaque événement.';

  @override
  String get settingCalendarIdleCloseMinutesTitle =>
      'Fermer en cas d\'inactivité';

  @override
  String get settingIdleCloseCompassDescription =>
      'Revient au tableau de bord après ce délai sans contact. Dans la disposition de Compass, Revenir au centre s\'applique à la place.';

  @override
  String get settingKioskAllowCalendarTitle => 'Calendrier';

  @override
  String get settingKioskAllowCalendarDescription =>
      'Ouvrir le calendrier familial depuis le menu du kiosque.';

  @override
  String get calendarWeekStartLocale => 'Selon la langue';

  @override
  String get calendarWeekStartSunday => 'Dimanche';

  @override
  String get calendarWeekStartMonday => 'Lundi';

  @override
  String get calendarWeekStartSaturday => 'Samedi';

  @override
  String get calendarIdleNever => 'Jamais';

  @override
  String get calendarIdle1Minute => '1 minute';

  @override
  String get calendarIdle2Minutes => '2 minutes';

  @override
  String get settingsMenuCalendar => 'Calendrier';

  @override
  String get settingsMenuCalendarSummary =>
      'Calendriers familiaux de Home Assistant';

  @override
  String get fleetTheCalendarsHiddenWithTheirChips =>
      'les calendriers masqués par leurs pastilles';

  @override
  String get settingCalendarFaceFocusTitle =>
      'Mettre en avant la personne au kiosque';

  @override
  String get settingCalendarFaceFocusDescription =>
      'Entoure la puce de la personne au kiosque, place sa colonne en premier dans Jour et choisit son calendrier pour les nouveaux événements.';

  @override
  String get settingCameraEnabledTitle => 'Activer la caméra';

  @override
  String get settingCameraEnabledDescription =>
      'L\'utilisation de la caméra augmente la charge du CPU et la chaleur, ce qui peut réduire la durée de vie de la batterie et de l\'appareil.';

  @override
  String get settingCameraDeviceTitle => 'Caméra';

  @override
  String get settingCameraDeviceDescription => 'Quelle caméra utiliser.';

  @override
  String get settingCameraRotationTitle => 'Rotation de la caméra';

  @override
  String get settingCameraRotationDescription =>
      'Faites pivoter l\'image de la caméra si elle apparaît de côté ou à l\'envers.';

  @override
  String get cameraRotationAutomatic => 'Automatique';

  @override
  String get cameraRotationClockwise => '90° dans le sens horaire';

  @override
  String get cameraRotationUpsideDown => '180°';

  @override
  String get cameraRotationCounterclockwise => '90° dans le sens antihoraire';

  @override
  String get settingCameraSnapshotResolutionTitle =>
      'Résolution des instantanés';

  @override
  String get settingCameraSnapshotResolutionDescription =>
      'Une valeur plus élevée donne une image plus nette mais consomme davantage de CPU et de bande passante.';

  @override
  String get settingCameraDisableDetectionSnapshotsTitle =>
      'Désactiver les instantanés lors d\'une détection';

  @override
  String get settingCameraDisableDetectionSnapshotsDescription =>
      'Empêcher les instantanés automatiques déclenchés par la détection. La détection de mouvement, de visage, de présence et de gestes continue de fonctionner. Les demandes manuelles et les instantanés continus peuvent toujours capturer des images.';

  @override
  String get settingCameraSnapshotsTitle => 'Instantanés continus';

  @override
  String get settingCameraSnapshotsDescription =>
      'Publier régulièrement un nouvel instantané de la caméra dans Home Assistant, à intervalle fixe.';

  @override
  String get settingCameraSnapshotIntervalTitle => 'Intervalle des instantanés';

  @override
  String get settingCameraSnapshotIntervalDescription =>
      'Secondes entre les instantanés.';

  @override
  String get cameraFront => 'Avant';

  @override
  String get cameraBack => 'Arrière';

  @override
  String get cameraExternal => 'Externe';

  @override
  String get cameraOnlyCamera => 'La seule caméra que possède cet appareil.';

  @override
  String get cameraFlashlightHeading => 'Lampe torche';

  @override
  String get settingCameraFlashlightTitle => 'Allumer la lampe torche';

  @override
  String get settingCameraFlashlightDescription =>
      'Utiliser le flash de la caméra comme éclairage continu.';

  @override
  String get settingMotionSensorTitle => 'Capteur de mouvement';

  @override
  String get settingMotionSensorDescription =>
      'Exposer le mouvement comme capteur Home Assistant. ATTENTION : garde la caméra en fonctionnement en permanence, même lorsque l\'écran est éteint.';

  @override
  String get settingMotionSensorOffDelayTitle =>
      'Retour à l\'état inactif après';

  @override
  String get settingMotionSensorOffDelayDescription =>
      'Secondes sans mouvement avant que le capteur repasse à l\'état inactif.';

  @override
  String get settingMotionFpsTitle =>
      'Fréquence d\'images pour la détection de mouvement';

  @override
  String get settingMotionFpsDescription =>
      'Nombre d\'images par seconde analysées pour détecter un mouvement. Une valeur plus basse ménage le CPU ; 2 suffit largement pour remarquer quelqu\'un qui approche.';

  @override
  String get settingMotionStartDelayTitle => 'Délai de démarrage';

  @override
  String get settingMotionStartDelayDescription =>
      'Ignorer le mouvement pendant cette durée après le démarrage de la caméra, pour les appareils dont la caméra bouge physiquement à l\'ouverture.';

  @override
  String get settingMotionSensitivityTitle => 'Sensibilité au mouvement';

  @override
  String get settingMotionSensitivityDescription =>
      'Une valeur plus élevée se déclenche pour des mouvements plus petits. 1 exige un grand changement dans l\'image ; 100 réagit au moindre mouvement.';

  @override
  String get cameraMotionPage => 'Capteur de mouvement';

  @override
  String get cameraMotionHint =>
      'Capteur de mouvement Home Assistant et paramètres de détection partagés';

  @override
  String get cameraNoCamera => 'Aucune caméra détectée';

  @override
  String get cameraNoCameraHelp =>
      'Cet appareil ne signale aucune caméra utilisable.';

  @override
  String get cameraCameraPermission => 'Autorisation de caméra manquante';

  @override
  String get cameraCameraPermissionHelp =>
      'Sans elle, la caméra ne peut pas être utilisée. La boîte de dialogue d\'autorisation apparaît sur l\'écran de la tablette.';

  @override
  String get cameraGrantOnDevice => 'Autoriser sur l\'appareil';

  @override
  String get cameraCameraBlocked =>
      'Bloqué. Android ne redemandera pas l\'autorisation : autorisez la caméra dans les paramètres de l\'application.';

  @override
  String get cameraCameraNeeded =>
      'Sans cela, la caméra ne peut pas être utilisée.';

  @override
  String get cameraAppSettings => 'Paramètres de l\'application';

  @override
  String get settingPersonSensorTitle => 'Activer le capteur de personnes';

  @override
  String get settingPersonSensorDescription =>
      'Exposer le capteur de présence de l\'appareil à Home Assistant comme capteur d\'occupation. Nécessite l\'autorisation d\'accès aux journaux ci-dessous.';

  @override
  String get cameraPersonPage => 'Capteur de personnes';

  @override
  String get cameraPersonHint =>
      'Capteur d\'occupation Home Assistant basé sur le capteur de présence de l\'appareil';

  @override
  String get cameraLatest => 'Dernier instantané';

  @override
  String get cameraNoSnapshot => 'Aucun instantané pour l\'instant.';

  @override
  String get cameraImageAlt => 'Dernier instantané de la caméra';

  @override
  String get cameraTakeSnapshot => 'Prendre un instantané';

  @override
  String get cameraSnapshotFailed => 'Échec de l\'instantané.';

  @override
  String cameraSnapshotError(String error) {
    return 'Échec de l\'instantané : $error';
  }

  @override
  String get cameraCameraDisabled =>
      'La caméra est désactivée dans les paramètres Caméra.';

  @override
  String get cameraSnapshotBusy => 'Un instantané est déjà en cours.';

  @override
  String get cameraPermissionDenied => 'Autorisation de caméra non accordée.';

  @override
  String get cameraDetectionDisabled =>
      'Les instantanés de détection sont désactivés.';

  @override
  String get cameraNoImage => 'La caméra n\'a renvoyé aucune image.';

  @override
  String get cameraTimedOut => 'La caméra n\'a pas répondu à temps.';

  @override
  String get cameraBackground =>
      'La caméra est indisponible tant que l\'application est en arrière-plan.';

  @override
  String get cameraJustNow => 'à l\'instant';

  @override
  String cameraSecondsAgo(String count) {
    return 'il y a $count secondes';
  }

  @override
  String get cameraMinuteAgo => 'il y a 1 minute';

  @override
  String cameraMinutesAgo(String count) {
    return 'il y a $count minutes';
  }

  @override
  String get cameraHourAgo => 'il y a 1 heure';

  @override
  String cameraHoursAgo(String count) {
    return 'il y a $count heures';
  }

  @override
  String get cameraDayAgo => 'il y a 1 jour';

  @override
  String cameraDaysAgo(String count) {
    return 'il y a $count jours';
  }

  @override
  String get cameraStatusHeading => 'État du flux';

  @override
  String get cameraClientsHeading => 'Clients connectés';

  @override
  String get cameraUnavailable => 'Indisponible';

  @override
  String get cameraStopped => 'Arrêté';

  @override
  String get cameraStreaming => 'En diffusion';

  @override
  String get cameraIdle => 'Inactif';

  @override
  String get cameraConnected => 'Connecté';

  @override
  String get cameraChecking => 'Vérification...';

  @override
  String get cameraCheckingStatus => 'Vérification de l\'état du flux...';

  @override
  String get cameraStatusUnavailable => 'État du flux indisponible.';

  @override
  String get cameraListenerStopped => 'L\'écouteur est arrêté.';

  @override
  String cameraViewer(String count, String resolution) {
    return '$count spectateur connecté. Vidéo réelle : $resolution.';
  }

  @override
  String cameraViewers(String count, String resolution) {
    return '$count spectateurs connectés. Vidéo réelle : $resolution.';
  }

  @override
  String get cameraReady =>
      'Prêt. L\'encodeur démarre lorsqu\'un spectateur se connecte.';

  @override
  String cameraFallback(String requested, String actual) {
    return 'Demandé : $requested. Fourni par la caméra : $actual.';
  }

  @override
  String cameraAudioError(String error) {
    return 'Audio : $error';
  }

  @override
  String get cameraAudioPaused =>
      'Audio en pause tant que le navigateur utilise le microphone.';

  @override
  String get cameraAudioStreaming => 'Diffusion audio du microphone.';

  @override
  String get cameraAudioIdle => 'Audio du microphone inactif.';

  @override
  String cameraDiscoveryError(String error) {
    return 'Découverte ONVIF : $error';
  }

  @override
  String get cameraOnvifUrl => 'URL ONVIF';

  @override
  String get cameraStreamUrl => 'URL du flux';

  @override
  String get cameraWaitingAddress => 'En attente d\'une adresse réseau';

  @override
  String get cameraClientsUnavailable =>
      'Informations sur les clients indisponibles.';

  @override
  String get cameraNoClients => 'Aucun client connecté.';

  @override
  String cameraClientDetails(String status, String transport, String port) {
    return '$status · $transport · Port $port';
  }

  @override
  String cameraConnectedFor(String duration) {
    return 'Connecté depuis $duration';
  }

  @override
  String cameraDurationSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String cameraDurationMinutes(String minutes, String seconds) {
    return '$minutes min $seconds s';
  }

  @override
  String cameraDurationHours(String hours, String minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get cameraCredentialsMissing =>
      'Définissez un nom d\'utilisateur et un mot de passe de diffusion pour activer l\'authentification.';

  @override
  String get cameraPortWaiting => 'En attente de la libération du port RTSP.';

  @override
  String get cameraListenerFailed => 'Impossible de démarrer l\'écouteur RTSP.';

  @override
  String get settingCameraRtspEnabledTitle => 'Activer la diffusion caméra';

  @override
  String get settingCameraRtspEnabledDescription =>
      'Partager la vidéo H.264 avec des clients RTSP ou ONVIF. L\'encodage vidéo ne fonctionne que lorsqu\'un spectateur est connecté. L\'encodage matériel est préféré, avec repli logiciel si nécessaire. Utilise la caméra sélectionnée dans les paramètres Caméra.';

  @override
  String get settingCameraStreamingProtocolTitle => 'Protocole de diffusion';

  @override
  String get settingCameraStreamingProtocolDescription =>
      'ONVIF permet aux clients compatibles de découvrir la caméra et de se connecter à son flux.';

  @override
  String get settingCameraRtspPortTitle => 'Port';

  @override
  String get settingCameraRtspPortDescription => 'Port du serveur RTSP.';

  @override
  String get settingCameraOnvifPortTitle => 'Port';

  @override
  String get settingCameraOnvifPortDescription => 'Port du serveur ONVIF.';

  @override
  String get settingCameraRtspResolutionTitle => 'Résolution';

  @override
  String get settingCameraRtspResolutionDescription =>
      'Tailles de diffusion prises en charge pour la caméra et l\'encodeur sélectionnés. La vidéo suit l\'orientation de l\'appareil.';

  @override
  String get settingCameraRtspAnalysisTitle =>
      'Analyse de mouvement pendant la diffusion';

  @override
  String get settingCameraRtspAnalysisDescription =>
      'Garder la détection de mouvement, de visage et les gestes de la main disponibles tant que des spectateurs sont connectés. Désactiver ceci peut permettre des résolutions plus élevées. Les instantanés utilisent alors des images vidéo à la résolution de diffusion.';

  @override
  String get settingCameraRtspFpsTitle => 'Fréquence d\'images';

  @override
  String get settingCameraRtspFpsDescription =>
      'Fréquence d\'images vidéo cible par seconde. Le mouvement conserve sa propre fréquence d\'analyse. La diffusion réelle dépend de la caméra.';

  @override
  String get settingCameraRtspBitrateTitle => 'Débit binaire';

  @override
  String get settingCameraRtspBitrateDescription =>
      'Débit vidéo cible. Une valeur plus élevée améliore le niveau de détail mais consomme davantage de bande passante réseau.';

  @override
  String get settingCameraRtspAudioTitle => 'Inclure l\'audio du microphone';

  @override
  String get settingCameraRtspAudioDescription =>
      'Inclure l\'audio du microphone dans le flux caméra. Partage vos paramètres de microphone. ATTENTION : utilisation accrue du CPU.';

  @override
  String get settingCameraRtspAuthTitle => 'Exiger une authentification';

  @override
  String get settingCameraRtspAuthDescription =>
      'Exige un nom d’utilisateur et un mot de passe pour regarder le flux. L’authentification n’active pas le chiffrement.';

  @override
  String get settingCameraRtspUsernameTitle => 'Nom d\'utilisateur';

  @override
  String get settingCameraRtspUsernameDescription =>
      'Nom d\'utilisateur pour les clients de diffusion.';

  @override
  String get settingCameraRtspPasswordTitle => 'Mot de passe';

  @override
  String get settingCameraRtspPasswordDescription =>
      'Définir un mot de passe pour démarrer le flux authentifié.';

  @override
  String get cameraStreamingPage => 'Diffusion RTSP et ONVIF';

  @override
  String get cameraStreamingHint =>
      'Partager la caméra de l\'appareil via RTSP ou ONVIF';

  @override
  String get cameraPortError =>
      'Saisissez un numéro de port entier entre 1024 et 65535.';

  @override
  String get cameraUsernameError =>
      'Utilisez 1 à 64 caractères sans espaces, guillemets, deux-points ni barres obliques inverses.';

  @override
  String get cameraNoSizes => 'Aucune taille prise en charge disponible';

  @override
  String get cameraNoSizesHelp =>
      'Aucune taille prise en charge disponible. Vérifiez la connexion de la caméra.';

  @override
  String get cameraResolutionSupport => 'Prise en charge de la résolution';

  @override
  String get cameraCheckingSizes =>
      'Vérification de la prise en charge de la caméra et de l\'encodeur H.264...';

  @override
  String get cameraSupportedSizes =>
      'Seules les tailles prises en charge par la caméra et l\'encodeur H.264 avec les paramètres de diffusion actuels sont listées.';

  @override
  String cameraExtraSizes(String sizes) {
    return 'Désactivez l\'analyse de mouvement pendant la diffusion pour aussi utiliser $sizes.';
  }

  @override
  String get cameraAnalysisOff =>
      'La détection de mouvement, de visage et les gestes de la main sont suspendus tant que des spectateurs sont connectés. Les instantanés utilisent des images vidéo à la résolution de diffusion.';

  @override
  String cameraRejectedSizes(String sizes) {
    return 'L\'encodeur ne peut pas utiliser $sizes avec ces paramètres.';
  }

  @override
  String cameraRejectedCount(String count) {
    return '$count tailles de caméra sont exclues car l\'encodeur ne peut pas les utiliser avec ces paramètres.';
  }

  @override
  String get cameraCaptureRejected =>
      'D\'autres tailles de caméra sont indisponibles dans la configuration de capture actuelle.';

  @override
  String get cameraMotionEventsHeading => 'Événements de mouvement';

  @override
  String get settingCameraOnvifEventsTitle =>
      'Envoyer les événements de mouvement';

  @override
  String get settingCameraOnvifEventsDescription =>
      'Prévient les clients ONVIF, comme les NVR, quand un mouvement est détecté.';

  @override
  String get settingCameraOnvifEventsSourceTitle => 'Source du mouvement';

  @override
  String get settingCameraOnvifEventsSourceDescription =>
      'Le capteur qui envoie les événements de mouvement.';

  @override
  String get cameraOnvifEventsSourceCamera =>
      'Capteur de mouvement de la caméra';

  @override
  String get cameraOnvifEventsSourcePerson => 'Capteur de personnes';

  @override
  String get cameraOnvifEventsSourceEntity => 'Capteur Home Assistant';

  @override
  String get cameraOnvifEventsMotionSensorOff =>
      'Le capteur de mouvement de la caméra est désactivé. Activez-le dans Caméra > Capteur de mouvement.';

  @override
  String get cameraOnvifEventsAnalysisOff =>
      'Analyse de mouvement pendant la diffusion est désactivée : la caméra ne peut donc pas détecter de mouvement tant qu\'un spectateur est connecté.';

  @override
  String get cameraOnvifEventsPersonSensorOff =>
      'Le capteur de personnes est désactivé. Activez-le dans Caméra > Capteur de personnes.';

  @override
  String get cameraOverlaysHeading => 'Superpositions';

  @override
  String get settingCameraRtspDateTimeTitle => 'Afficher la date et l\'heure';

  @override
  String get settingCameraRtspDateTimeDescription =>
      'Afficher la date et l\'heure de l\'appareil dans le coin supérieur gauche de la vidéo, selon son format de date et son réglage 12/24 heures.';

  @override
  String get settingCameraRtspDateTimeBackgroundTitle => 'Fond noir';

  @override
  String get settingCameraRtspDateTimeBackgroundDescription =>
      'Ajouter un fond noir derrière la date et l\'heure pour une meilleure visibilité.';

  @override
  String get settingCameraRtspTlsTitle => 'Chiffrer le flux';

  @override
  String get settingCameraRtspTlsDescription =>
      'Utilise TLS pour chiffrer la vidéo et l’audio. Nécessite un lecteur compatible.';

  @override
  String get cameraStreamsNameRequired => 'nom requis';

  @override
  String get cameraStreamsBaseUrlRequired =>
      'une valeur baseUrl HTTP ou HTTPS valide est requise';

  @override
  String get cameraStreamsServerNotFound => 'serveur introuvable';

  @override
  String get cameraStreamsInvalidStreamList =>
      'Go2RTC a renvoyé une liste de flux invalide';

  @override
  String get cameraStreamsKindRequired => 'kind doit être go2rtc, whep ou ha';

  @override
  String get cameraStreamsProtocolRequired =>
      'preferredProtocol doit être auto, webrtc, hls ou mjpeg';

  @override
  String get cameraStreamsServerRequired => 'un serverId valide est requis';

  @override
  String get cameraStreamsStreamRequired => 'streamName requis';

  @override
  String get cameraStreamsEntityRequired => 'un entityId camera.* est requis';

  @override
  String get cameraStreamsSnapshotSourceInvalid =>
      'snapshotSource doit être auto, entity, url ou off';

  @override
  String get cameraStreamsSnapshotEntityRequired =>
      'un snapshotEntityId camera.* est requis';

  @override
  String get cameraStreamsSnapshotUrlRequired =>
      'une URL d\'instantané valide est requise';

  @override
  String get cameraStreamsWhepRequired => 'une URL WHEP valide est requise';

  @override
  String get cameraStreamsCameraNotFound => 'caméra introuvable';

  @override
  String get cameraStreamsListRequired => 'cameraIds doit être une liste';

  @override
  String get cameraStreamsViewCount =>
      'une vue doit contenir de 1 à 12 caméras';

  @override
  String get cameraStreamsRepeatedCamera =>
      'une caméra ne peut apparaître qu\'une fois par vue';

  @override
  String get cameraStreamsUnknownViewCamera =>
      'la vue contient une caméra inconnue';

  @override
  String get cameraStreamsUniqueViewName => 'le nom de la vue doit être unique';

  @override
  String get cameraStreamsGridRange =>
      'la grille doit être comprise entre 1 et 12';

  @override
  String get cameraStreamsGridTooSmall =>
      'la grille est plus petite que le nombre de caméras';

  @override
  String get cameraStreamsViewNotFound => 'vue introuvable';

  @override
  String get cameraStreamsDefaultViewDelete =>
      'la vue par défaut ne peut pas être supprimée ; videz-la à la place';

  @override
  String get cameraStreamsViewEmpty => 'la vue ne contient aucune caméra';

  @override
  String cameraStreamsHaReadFailed(String error) {
    return 'impossible de lire Home Assistant : $error';
  }

  @override
  String cameraStreamsConnectFailed(String server, String error) {
    return 'impossible de se connecter à $server : $error';
  }

  @override
  String get cameraStreamsHaUnavailable =>
      'Home Assistant n\'est pas configuré ou est injoignable';

  @override
  String cameraStreamsHttpError(String status) {
    return 'Go2RTC a renvoyé HTTP $status';
  }

  @override
  String get cameraStreamsImportHa =>
      'Importer des caméras depuis Home Assistant';

  @override
  String get cameraStreamsImportHaHelp =>
      'Ajouter toutes les caméras du Home Assistant connecté, en lecture via WebRTC, HLS ou MJPEG. Réimporter fusionne les nouvelles caméras.';

  @override
  String get cameraStreamsImportFailed => 'Échec de l\'importation';

  @override
  String get cameraStreamsImportComplete => 'Importation terminée';

  @override
  String cameraStreamsImportCounts(String added, String missing) {
    return '$added ajoutées, $missing manquantes.';
  }

  @override
  String get settingCameraAllowH265Title => 'Autoriser les flux H.265';

  @override
  String get settingCameraAllowH265Description =>
      'Lire les flux caméra H.265 tels quels. Un appareil incapable de décoder le H.265 affiche une image vide à la place.';

  @override
  String get settingCameraPreferHlsTitle => 'Préférer HLS à WebRTC';

  @override
  String get settingCameraPreferHlsGo2RtcDescription =>
      'Diffuser d\'abord les caméras Go2RTC et Home Assistant via HLS. Pour les appareils incapables de lire le WebRTC ; ajoute quelques secondes de délai.';

  @override
  String get settingCameraSnapshotWhileConnectingTitle =>
      'Afficher un instantané pendant la connexion';

  @override
  String get settingCameraSnapshotWhileConnectingDescription =>
      'Afficher une image fixe jusqu\'au démarrage du flux en direct.';

  @override
  String get settingCameraSingleAudioTitle =>
      'Jouer le son pour une seule caméra';

  @override
  String get settingCameraSingleAudioDescription =>
      'Jouer le son de la caméra quand une seule caméra est à l\'écran. Les grilles avec plusieurs caméras restent silencieuses.';

  @override
  String get settingCameraPinchZoomTitle =>
      'Pincer pour zoomer sur une seule caméra';

  @override
  String get settingCameraPinchZoomDescription =>
      'Zoomer dans l\'image avec deux doigts quand une seule caméra est à l\'écran. Faites glisser pour vous déplacer, appuyez deux fois pour réinitialiser.';

  @override
  String get settingCameraAutoDismissSecondsTitle =>
      'Fermer automatiquement après';

  @override
  String get settingCameraAutoDismissCompassDescription =>
      'Ferme une vue caméra ouverte après ce délai. 0 la laisse affichée. L\'économiseur d\'écran caméra n\'est pas affecté. Dans la disposition de Compass, Revenir au centre s\'applique à la place.';

  @override
  String get cameraStreamsPlayback => 'Lecture';

  @override
  String get cameraStreamsOff => 'Désactivé';

  @override
  String cameraStreamsSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String get cameraStreamsGridHelp =>
      'Les grilles avec plusieurs caméras sont vidéo uniquement. Pour les appareils peu puissants, utilisez des flux Go2RTC en résolution réduite dans les vues et définissez éventuellement un flux plein écran distinct.';

  @override
  String get cameraStreamsServers => 'Serveurs Go2RTC';

  @override
  String get cameraStreamsImportStreams => 'Importer les flux';

  @override
  String get cameraStreamsDeleteServer => 'Supprimer le serveur';

  @override
  String get cameraStreamsAddServer => 'Ajouter un serveur Go2RTC';

  @override
  String get cameraStreamsAddServerHelp =>
      'Se connecter à un serveur et importer ses flux.';

  @override
  String get cameraStreamsEditServer => 'Modifier le serveur';

  @override
  String get cameraStreamsName => 'Nom';

  @override
  String get cameraStreamsBaseUrl => 'URL de base';

  @override
  String get cameraStreamsUsername => 'Nom d\'utilisateur (facultatif)';

  @override
  String get cameraStreamsNewPassword =>
      'Nouveau mot de passe (laisser vide pour conserver)';

  @override
  String get cameraStreamsPassword => 'Mot de passe (facultatif)';

  @override
  String get cameraStreamsInvalidCertificate =>
      'Autoriser un certificat TLS invalide';

  @override
  String get cameraStreamsSaveServerFailed =>
      'Impossible d\'enregistrer le serveur';

  @override
  String get cameraStreamsDeleteServerHelp =>
      'Ses caméras seront retirées de toutes les vues.';

  @override
  String get cameraStreamsCameras => 'Caméras';

  @override
  String get cameraStreamsNoCameras => 'Aucune caméra configurée';

  @override
  String get cameraStreamsNoCamerasHelp =>
      'Importez des caméras depuis Home Assistant ou Go2RTC, ou ajoutez-en une manuellement.';

  @override
  String get cameraStreamsDeleteCamera => 'Supprimer la caméra';

  @override
  String get cameraStreamsAddManually => 'Ajouter une caméra manuellement';

  @override
  String get cameraStreamsAddManuallyHelp =>
      'Utilisez un nom de flux Go2RTC, une URL WHEP ou une entité caméra Home Assistant.';

  @override
  String get cameraStreamsUnknownCamera => 'Caméra inconnue';

  @override
  String get cameraStreamsUnknownServer => 'Serveur inconnu';

  @override
  String get cameraStreamsMissing => ' (manquant)';

  @override
  String get cameraStreamsAddCamera => 'Ajouter une caméra';

  @override
  String get cameraStreamsEditCamera => 'Modifier la caméra';

  @override
  String get cameraStreamsType => 'Type';

  @override
  String get cameraStreamsGo2RtcStream => 'Flux Go2RTC';

  @override
  String get cameraStreamsDirectWhep => 'URL WHEP directe';

  @override
  String get cameraStreamsHaCamera => 'Caméra Home Assistant';

  @override
  String get cameraStreamsEntity => 'Entité caméra';

  @override
  String get cameraStreamsProtocol => 'Protocole préféré';

  @override
  String get cameraStreamsAuto => 'Auto';

  @override
  String get cameraStreamsServer => 'Serveur';

  @override
  String get cameraStreamsStreamName => 'Nom du flux';

  @override
  String get cameraStreamsGo2RtcStreamName => 'Nom du flux Go2RTC';

  @override
  String get cameraStreamsFullscreen => 'Flux plein écran (facultatif)';

  @override
  String get cameraStreamsSnapshot => 'Instantané pendant la connexion';

  @override
  String get cameraStreamsSnapshotOwn => 'De cette caméra';

  @override
  String get cameraStreamsSnapshotGo2Rtc => 'De Go2RTC';

  @override
  String get cameraStreamsSnapshotHaCamera => 'D\'une caméra Home Assistant';

  @override
  String get cameraStreamsSnapshotUrlSource => 'D\'une URL';

  @override
  String get cameraStreamsSnapshotCamera => 'Caméra de l\'instantané';

  @override
  String get cameraStreamsSnapshotUrl => 'URL de l\'instantané';

  @override
  String get cameraStreamsWhep => 'URL WHEP';

  @override
  String get cameraStreamsSaveCameraFailed =>
      'Impossible d\'enregistrer la caméra';

  @override
  String get cameraStreamsDeleteCameraHelp =>
      'Elle sera retirée de toutes les vues.';

  @override
  String get cameraStreamsLoadFailed => 'Impossible de charger les caméras.';

  @override
  String get cameraStreamsDeleteUnused => 'Supprimer les caméras inutilisées';

  @override
  String get cameraStreamsDeleteUnusedConfirm =>
      'Supprimer les caméras inutilisées ?';

  @override
  String cameraStreamsOneUnusedCamera(String count) {
    return '$count caméra n\'est dans aucune vue.';
  }

  @override
  String cameraStreamsManyUnusedCameras(String count) {
    return '$count caméras ne sont dans aucune vue.';
  }

  @override
  String get cameraStreamsViews => 'Vues';

  @override
  String get cameraStreamsEmptyView => 'Aucune caméra pour l\'instant';

  @override
  String get cameraStreamsNamesShown => 'Noms affichés';

  @override
  String get cameraStreamsNamesHidden => 'Noms masqués';

  @override
  String get cameraStreamsShowView => 'Afficher la vue';

  @override
  String get cameraStreamsDeleteView => 'Supprimer la vue';

  @override
  String get cameraStreamsCreateView => 'Créer une vue caméra';

  @override
  String get cameraStreamsAddFirst => 'Ajoutez d\'abord une caméra.';

  @override
  String get cameraStreamsChooseCameras =>
      'Choisissez jusqu\'à 12 caméras et classez-les dans l\'ordre voulu.';

  @override
  String get cameraStreamsShowFailed => 'Impossible d\'afficher la vue';

  @override
  String get cameraStreamsShowFailedRemote => 'Impossible d\'afficher la vue';

  @override
  String get cameraStreamsEditView => 'Modifier la vue';

  @override
  String get cameraStreamsViewId => 'ID de la vue';

  @override
  String get cameraStreamsShowNames => 'Afficher les noms des caméras';

  @override
  String get cameraStreamsShowNamesHelp =>
      'Afficher une étiquette au-dessus de chaque caméra.';

  @override
  String get cameraStreamsGrid => 'Grille';

  @override
  String cameraStreamsOneCamera(String count) {
    return '$count caméra';
  }

  @override
  String cameraStreamsManyCameras(String count) {
    return '$count caméras';
  }

  @override
  String get cameraStreamsInView => 'Dans cette vue';

  @override
  String get cameraStreamsAvailable => 'Disponible';

  @override
  String cameraStreamsPosition(String position) {
    return 'Position $position';
  }

  @override
  String get cameraStreamsMissingGo2Rtc => 'Absent de Go2RTC';

  @override
  String get cameraStreamsSaveViewFailed => 'Impossible d\'enregistrer la vue';

  @override
  String cameraStreamsDeleteNamed(String name) {
    return 'Supprimer $name ?';
  }

  @override
  String get cameraStreamsCannotUndo => 'Cette action est irréversible.';

  @override
  String get cameraStreamsShow => 'Afficher';

  @override
  String get cameraStreamsStop => 'Arrêter';

  @override
  String get settingAnalyticsBasicTitle => 'Statistiques de base';

  @override
  String get settingAnalyticsBasicDescription =>
      'Informations sur votre appareil, telles que le modèle, la version d\'Android, la version de l\'application, la taille de l\'écran et la langue.';

  @override
  String get settingAnalyticsUsageTitle => 'Utilisation';

  @override
  String get settingAnalyticsUsageDescription =>
      'Détails de votre utilisation de Kiosk Satellite.';

  @override
  String get settingAnalyticsDiagnosticsTitle => 'Diagnostics';

  @override
  String get settingAnalyticsDiagnosticsDescription =>
      'Partager les rapports de plantage en cas d\'erreurs inattendues.';

  @override
  String get deviceAnalyticsPage => 'Kiosk Satellite Analytics';

  @override
  String get deviceAnalyticsIntro =>
      'Partagez des informations anonymisées de votre installation pour aider à améliorer Kiosk Satellite et orienter l\'attention portée aux appareils et fonctionnalités.';

  @override
  String get deviceAnalyticsLearn =>
      'Découvrez comment nous traitons vos données';

  @override
  String get deviceAnalyticsLearnHelp =>
      'Ce que Kiosk Satellite Analytics envoie, et ce qui n\'est jamais envoyé.';

  @override
  String get deviceExportConfig => 'Exporter la configuration';

  @override
  String get deviceExportConfigDashboardsHelp =>
      'Enregistrer tous les paramètres, le stockage local de la page et les tableaux de bord natifs dans un fichier.';

  @override
  String get deviceExportConfigDashboardsRemoteHelp =>
      'Télécharger tous les paramètres, le stockage local de la page et les tableaux de bord natifs.';

  @override
  String get deviceImportConfig => 'Importer une configuration';

  @override
  String get deviceImportConfigHelp =>
      'Remplacer les paramètres de cet appareil à partir d\'un fichier exporté.';

  @override
  String get deviceExportFailed => 'Échec de l\'exportation';

  @override
  String get deviceExported => 'Configuration exportée';

  @override
  String get deviceImportFailed => 'Échec de l\'importation';

  @override
  String get deviceInvalidJson => 'Ce fichier n\'est pas un JSON valide.';

  @override
  String get deviceImportComplete => 'Importation terminée';

  @override
  String deviceAppliedSettings(String count) {
    return '$count paramètres appliqués.';
  }

  @override
  String deviceAppliedReload(String count) {
    return '$count paramètres appliqués. La page va peut-être se recharger.';
  }

  @override
  String get deviceReplaceOriginal => 'Remplacer l\'appareil d\'origine';

  @override
  String get deviceReplaceQuestion =>
      'Remplacer les paramètres de cet appareil par ceux du fichier ? La page va peut-être se recharger.';

  @override
  String get deviceNewDevice => 'Configurer comme nouvel appareil';

  @override
  String get deviceReplaceIdentity =>
      'Conserve le nom et l\'identité ESPHome de la sauvegarde ; l\'appareil d\'origine doit rester hors ligne.';

  @override
  String get deviceNewIdentity =>
      'Attribue son propre nom et sa propre identité ESPHome, afin que les deux appareils soient uniques.';

  @override
  String get deviceRestoreStorage =>
      'Restaurer le stockage local de la Webview';

  @override
  String get deviceRestoreStorageHelp =>
      'Inclut la session Home Assistant connectée et la sélection assist_satellite de Voice Satellite : deux appareils ne doivent pas partager le même satellite.';

  @override
  String get deviceImportDashboards => 'Importer les tableaux de bord natifs';

  @override
  String get deviceImportDashboardsWarning =>
      'Remplace les tableaux de bord de même ID sur ce kiosque. Si ce kiosque fait partie d\'une flotte qui partage les tableaux de bord natifs, ils sont enregistrés sur le leader de la flotte et remplacent ses tableaux de bord sur chaque kiosque de la flotte.';

  @override
  String get deviceDownload => 'Télécharger';

  @override
  String get deviceChooseFile => 'Choisir un fichier…';

  @override
  String get deviceImportFailedSentence => 'Échec de l\'importation.';

  @override
  String deviceReplaceNamed(String name) {
    return 'Remplacer « $name »';
  }

  @override
  String get settingDeviceNameTitle => 'Nom de l\'appareil';

  @override
  String get settingDeviceNameDescription =>
      'Nom d\'affichage indiqué dans la gestion à distance et utilisé comme nom d\'appareil publié dans Home Assistant.';

  @override
  String get settingDeviceHostnameTitle => 'Nom mDNS';

  @override
  String get settingDeviceHostnameDescription =>
      'Accédez à l\'administration à distance avec ce nom et le port configuré sur le réseau local. Effacez-le pour reprendre le nom de l\'appareil.';

  @override
  String get settingDisableImpellerTitle => 'Moteur de rendu historique';

  @override
  String get settingDisableImpellerDescription =>
      'Utiliser l\'ancien moteur de rendu Skia, pour les anciens GPU qui plantent au démarrage. S\'active automatiquement après deux plantages de ce type ; prend effet au prochain démarrage de l\'application.';

  @override
  String get settingLegacyWebViewTitle => 'Moteur de rendu WebView historique';

  @override
  String get settingLegacyWebViewDescription =>
      'Dessiner le tableau de bord dans une texture, pour les anciens GPU qui plantent à son apparition. S\'active automatiquement quand l\'appareil en a besoin ; prend effet au prochain démarrage de l\'application.';

  @override
  String get deviceHostnamePlaceholder =>
      'Défini à partir du nom de l\'appareil';

  @override
  String get deviceConfiguration => 'Configuration';

  @override
  String get devicePermissionsManager => 'Gestionnaire d\'autorisations';

  @override
  String get deviceOptions => 'Options';

  @override
  String get deviceStatus => 'État';

  @override
  String get deviceConnection => 'Connexion';

  @override
  String get devicePermissions => 'Autorisations';

  @override
  String get deviceHelp => 'Aide';

  @override
  String get deviceAccess => 'Accès';

  @override
  String get deviceReading => 'Lecture…';

  @override
  String get deviceChecking => 'Vérification...';

  @override
  String get deviceUnavailable => 'État indisponible.';

  @override
  String get deviceGrantOnDevice => 'Autoriser sur l\'appareil';

  @override
  String get deviceAppSettings => 'Paramètres de l\'application';

  @override
  String get deviceCopyCommand => 'Copier la commande';

  @override
  String get deviceOpenGuide => 'Ouvrir le guide';

  @override
  String get deviceNotSet => 'Non défini';

  @override
  String get deviceGranted => 'Autorisé';

  @override
  String get deviceNotGranted => 'Non autorisé';

  @override
  String get deviceMissing => 'Manquant';

  @override
  String get deviceNotOffered => 'Non proposé';

  @override
  String get deviceOn => 'activé';

  @override
  String get deviceOff => 'désactivé';

  @override
  String get deviceServiceHint =>
      'État, ce qui le maintient actif, autorisations requises';

  @override
  String get deviceRemoteHintActual =>
      'Gérer ce kiosque depuis un navigateur sur votre réseau';

  @override
  String get deviceUpdatesHint =>
      'Où l\'application recherche les nouvelles versions';

  @override
  String get deviceShizukuHint =>
      'Connexion, autorisations Android et configuration';

  @override
  String get deviceHelperHint =>
      'État des mises à jour silencieuses, configuration et instructions ADB';

  @override
  String get deviceAnalyticsHint =>
      'Partager des informations anonymisées pour aider à améliorer Kiosk Satellite';

  @override
  String get deviceHardwareHint =>
      'Modèle, version d\'Android, adresses, mémoire, temps de fonctionnement';

  @override
  String get deviceHaHint => 'Connexion, version et ce que le kiosque affiche';

  @override
  String get deviceWebViewHint =>
      'Version du moteur, rendu et agent utilisateur';

  @override
  String get devicePasswordSet => '•••••• (défini)';

  @override
  String get deviceSaveFailed =>
      'Impossible d\'enregistrer ce paramètre. Réessayez.';

  @override
  String get deviceOpenSettingsDevice =>
      'Ouvrir les paramètres sur l\'appareil';

  @override
  String get deviceHardwareButtons => 'Boutons physiques';

  @override
  String get deviceHardwareButtonsHeld =>
      'Les boutons de l\'appareil atteignent les gestes et Voice Satellite.';

  @override
  String get deviceHardwareButtonsMissing =>
      'Les boutons de l\'appareil ne font rien tant que le service des boutons n\'est pas activé.';

  @override
  String get deviceHeadlessAdbMicrophone =>
      'Cet appareil n\'a pas d\'écran. Accordez-la par adb : adb shell pm grant me.jxl.kiosk_satellite android.permission.RECORD_AUDIO';

  @override
  String get deviceHeadlessAdbNotifications =>
      'Cet appareil n\'a pas d\'écran. Accordez-la par adb : adb shell pm grant me.jxl.kiosk_satellite android.permission.POST_NOTIFICATIONS';

  @override
  String get deviceHeadlessAdbLocation =>
      'Cet appareil n\'a pas d\'écran. Accordez-la par adb : adb shell pm grant me.jxl.kiosk_satellite android.permission.ACCESS_FINE_LOCATION';

  @override
  String get deviceHeadlessAdbBluetooth =>
      'Cet appareil n\'a pas d\'écran. Accordez-la par adb : adb shell pm grant me.jxl.kiosk_satellite android.permission.BLUETOOTH_SCAN, puis de même pour BLUETOOTH_CONNECT';

  @override
  String get deviceHeadlessAdbBattery =>
      'Cet appareil n\'a pas d\'écran. Accordez-la par adb : adb shell dumpsys deviceidle whitelist +me.jxl.kiosk_satellite';

  @override
  String get deviceHeadlessAdbStorage =>
      'Cet appareil n\'a pas d\'écran. Accordez-la par adb : adb shell pm grant me.jxl.kiosk_satellite android.permission.READ_EXTERNAL_STORAGE, puis de même pour WRITE_EXTERNAL_STORAGE';

  @override
  String get deviceHeadlessAdbButtons =>
      'Cet appareil n\'a pas d\'écran. Activez-le par adb : adb shell settings put secure enabled_accessibility_services me.jxl.kiosk_satellite/.HeadlessKeyService, puis adb shell settings put secure accessibility_enabled 1';

  @override
  String get deviceHeadlessAdbButtonsRestart =>
      'Le service des boutons est activé mais n\'a pas démarré. Redémarrez l\'appareil pour le démarrer : adb reboot';

  @override
  String get deviceHardwarePage => 'Matériel';

  @override
  String get deviceWebViewPage => 'WebView';

  @override
  String get deviceModel => 'Modèle de l\'appareil';

  @override
  String get deviceAndroidVersion => 'Version d\'Android';

  @override
  String get deviceAndroidBuild => 'Build Android';

  @override
  String get deviceIpv4 => 'Adresse IPv4';

  @override
  String get deviceIpv6 => 'Adresses IPv6';

  @override
  String get deviceAppUptime => 'Temps de fonctionnement de l\'application';

  @override
  String get deviceNetworkUptime => 'Temps de fonctionnement réseau';

  @override
  String get deviceCpuUsage => 'Utilisation du CPU';

  @override
  String get deviceCpuClock => 'Fréquence du CPU';

  @override
  String get deviceCpuTemp => 'Température du CPU';

  @override
  String get deviceBatteryLevel => 'Niveau de batterie';

  @override
  String get deviceBatteryTemp => 'Température de la batterie';

  @override
  String get deviceScreenBrightness => 'Luminosité de l\'écran';

  @override
  String get deviceScreenStatus => 'État de l\'écran';

  @override
  String get deviceScreenSize => 'Taille de l\'écran';

  @override
  String get deviceRam => 'RAM (libre/totale)';

  @override
  String get deviceStorage => 'Stockage interne (libre/total)';

  @override
  String get deviceHaUrl => 'URL Home Assistant';

  @override
  String get deviceWakeDetection => 'Détection du mot de réveil';

  @override
  String get deviceWakeStatus => 'État du mot de réveil';

  @override
  String get deviceEngine => 'Moteur';

  @override
  String get deviceWakeWords => 'Mots de réveil';

  @override
  String get deviceStopWord => 'Mot d\'arrêt';

  @override
  String get deviceMotionDetection => 'Détection de mouvement';

  @override
  String get deviceFaceDetection => 'Détection de visage';

  @override
  String get deviceProvider => 'Fournisseur';

  @override
  String get deviceVersion => 'Version';

  @override
  String get deviceUserAgent => 'Agent utilisateur';

  @override
  String get devicePlugged => 'branché';

  @override
  String get deviceLowMemory => 'faible';

  @override
  String get deviceRequiredPermissions => 'Autorisations système requises';

  @override
  String get devicePermissionIntro =>
      'Les autorisations sont accordées sur cet appareil : chaque bouton ouvre donc ici une boîte de dialogue Android ou un écran de paramètres. Certaines marques ajoutent leur propre gestionnaire de batterie ou de démarrage automatique, qu\'Android ne peut pas signaler.';

  @override
  String get devicePermissionIntroRemote =>
      'Les autorisations sont accordées sur l\'appareil : chaque bouton ouvre donc là-bas une boîte de dialogue Android ou un écran de paramètres. Certaines marques ajoutent leur propre gestionnaire de batterie ou de démarrage automatique, qu\'Android ne peut pas signaler.';

  @override
  String get deviceMicrophone => 'Microphone';

  @override
  String get deviceMicrophoneHeld =>
      'Autorise l\'utilisation du microphone pour la détection du mot de réveil, la reconnaissance vocale et les appels d\'interphone.';

  @override
  String get deviceBattery => 'Batterie sans restriction';

  @override
  String get deviceBatteryHeld =>
      'Autorise le processus à s\'exécuter en arrière-plan sans être mis en pause ou arrêté.';

  @override
  String get deviceCamera => 'Caméra';

  @override
  String get deviceCameraHeld =>
      'La détection de mouvement et les instantanés peuvent utiliser la caméra.';

  @override
  String get deviceBluetooth => 'Appareils à proximité';

  @override
  String get deviceBluetoothHeld =>
      'Le proxy Bluetooth peut rechercher les appareils à proximité.';

  @override
  String get deviceNotifications => 'Notifications';

  @override
  String get deviceNotificationsHeld =>
      'Autorise la notification permanente du Kiosk Satellite Service, qui indique ce que le service maintient actif.';

  @override
  String get deviceOverlay => 'Affichage par-dessus d\'autres applications';

  @override
  String get deviceOverlayHeld =>
      'Kiosk Satellite peut se remettre lui-même au premier plan.';

  @override
  String get deviceWriteSettings => 'Modifier les paramètres système';

  @override
  String get deviceWriteSettingsHeld =>
      'Les changements de luminosité règlent la luminosité réelle de l\'écran.';

  @override
  String get deviceUiGuard => 'Protection de l\'interface système';

  @override
  String get deviceUiGuardHeld =>
      'Le panneau de notifications et l\'écran des applications récentes se ferment d\'eux-mêmes tant que l\'écran est protégé.';

  @override
  String get deviceDeviceAdmin => 'Administrateur de l\'appareil';

  @override
  String get deviceDeviceAdminHeld =>
      'Autorise l\'application à éteindre l\'écran.';

  @override
  String get deviceAllFiles => 'Accès à tous les fichiers';

  @override
  String get deviceAllFilesHeld =>
      'Le gestionnaire de fichiers peut parcourir le stockage partagé.';

  @override
  String get deviceUsageAccess => 'Accès à l\'utilisation';

  @override
  String get deviceUsageAccessHeld =>
      'Le capteur d\'application au premier plan peut nommer l\'application actuellement à l\'écran.';

  @override
  String get deviceLocation => 'Localisation';

  @override
  String get deviceLocationHeld =>
      'Les pages, la recherche Bluetooth et les capteurs de localisation peuvent utiliser la position de l\'appareil.';

  @override
  String get deviceMicBlocked =>
      'Bloqué. Android ne redemandera pas l\'autorisation : autorisez-la dans les paramètres de l\'application.';

  @override
  String get deviceMicMissing =>
      'La détection du mot de réveil est activée et rien n\'écoute.';

  @override
  String get deviceMicIdle =>
      'Nécessaire pour la détection du mot de réveil, l\'interphone et les pages qui demandent le microphone.';

  @override
  String get deviceBatteryMissing =>
      'Android peut mettre l\'application en pause lorsque l\'écran est éteint, ce qui coupe du même coup la connexion Home Assistant et les entités ESPHome.';

  @override
  String get deviceCameraMissing =>
      'La caméra est activée et ne peut pas être ouverte.';

  @override
  String get deviceCameraIdle =>
      'Nécessaire pour la détection de mouvement, les instantanés de caméra et les pages qui demandent la caméra.';

  @override
  String get deviceBluetoothMissing =>
      'Le proxy Bluetooth est activé et ne peut pas effectuer de recherche.';

  @override
  String get deviceBluetoothLocation =>
      'La recherche Bluetooth nécessite l\'autorisation de localisation.';

  @override
  String get deviceBluetoothLocationOff =>
      'La localisation est désactivée dans les paramètres de l\'appareil, la recherche Bluetooth ne trouve donc rien.';

  @override
  String get deviceBluetoothIdle =>
      'Nécessaire au proxy Bluetooth pour rechercher des appareils.';

  @override
  String get deviceNotificationMissing =>
      'Nécessaire pour afficher la notification permanente du Kiosk Satellite Service.';

  @override
  String get deviceOverlayMissing =>
      'Sans cela, l\'application ne peut pas se rouvrir après un plantage, une mise à jour ou un mot de réveil détecté derrière une autre application.';

  @override
  String get deviceOverlayIdle =>
      'Permet à l\'application de se remettre au premier plan, et au bouclier de verrouillage de couvrir tout l\'écran.';

  @override
  String get deviceBrightnessMissing =>
      'La luminosité n\'assombrit que la fenêtre de l\'application : le changement n\'est jamais répercuté sur l\'écran ni dans Home Assistant.';

  @override
  String get deviceBrightnessIdle =>
      'Nécessaire pour régler la luminosité réelle de l\'écran plutôt que d\'assombrir la fenêtre de l\'application.';

  @override
  String get deviceGuardMissing =>
      'Le panneau de notifications et l\'écran des applications récentes restent accessibles. Activez Kiosk Satellite dans Accessibilité.';

  @override
  String get deviceGuardIdle =>
      'Ferme le panneau de notifications et l\'écran des applications récentes tant que le mode kiosque protège l\'écran.';

  @override
  String get deviceAdminIdle =>
      'Permet d\'éteindre réellement l\'écran (coupure de l\'alimentation du panneau) au lieu de simplement l\'afficher en noir.';

  @override
  String get deviceFilesIdle =>
      'Permet au gestionnaire de fichiers de parcourir le stockage partagé plutôt que le seul dossier de l\'application.';

  @override
  String get deviceUsageIdle =>
      'Permet au capteur d\'application au premier plan de nommer des applications autres que Kiosk Satellite.';

  @override
  String get deviceLocationMissing =>
      'Android ne transmettra pas les résultats de recherche Bluetooth sans la localisation, et les capteurs de localisation ne peuvent pas lire le récepteur GPS.';

  @override
  String get deviceLocationIdle =>
      'Utilisé par les pages qui demandent votre position, par la recherche Bluetooth et par les capteurs de localisation ESPHome.';

  @override
  String get deviceServiceOverlayMissing =>
      'Sans cela, le service ne peut pas relancer le kiosque après un plantage ou une fermeture depuis les applications récentes.';

  @override
  String get deviceServiceOverlayIdle =>
      'Nécessaire pour relancer le kiosque après un plantage.';

  @override
  String get deviceListeningMissing =>
      'L\'écoute en arrière-plan est activée et rien n\'écoute.';

  @override
  String get deviceListeningIdle => 'Nécessaire à l\'écoute en arrière-plan.';

  @override
  String get deviceMotionIdle => 'Nécessaire à la détection de mouvement.';

  @override
  String get deviceBatteryAdb =>
      'Cet appareil n\'a pas d\'écran de paramètres pour cela. Accordez-la via adb : adb shell dumpsys deviceidle whitelist +me.jxl.kiosk_satellite';

  @override
  String get deviceOverlayAdb =>
      'Cet appareil n\'a pas d\'écran de paramètres pour cela. Accordez-la via adb : adb shell appops set me.jxl.kiosk_satellite SYSTEM_ALERT_WINDOW allow';

  @override
  String get deviceNotificationAccess => 'Accès aux notifications';

  @override
  String get deviceNotificationAccessHeld =>
      'Lecture en cours peut suivre les applications qui diffusent sur cet appareil.';

  @override
  String get deviceNotificationAccessMissing =>
      'Sans cela, Android ne liste aucune session multimédia, donc Lecture en cours ne peut pas suivre les applications qui diffusent sur cet appareil.';

  @override
  String get deviceNotificationAccessIdle =>
      'Permet à Lecture en cours de suivre les applications qui diffusent sur cet appareil.';

  @override
  String get settingRemoteEnabledTitle => 'Gestion à distance';

  @override
  String get settingRemoteEnabledDescription =>
      'Exécuter le serveur web d\'administration intégré.';

  @override
  String get settingRemotePortTitle => 'Port du serveur';

  @override
  String get settingRemotePortDescription =>
      'Port de l\'interface d\'administration à distance.';

  @override
  String get settingRemotePasswordTitle => 'Mot de passe d\'administration';

  @override
  String get settingRemotePasswordDescription =>
      'Requis pour se connecter à l\'interface à distance.';

  @override
  String get settingRemoteFleetDiscoveryTitle => 'Trouver d\'autres kiosques';

  @override
  String get settingRemoteFleetDiscoveryDescription =>
      'Annoncer cet appareil sur le réseau et lister les autres kiosques dans l\'administration à distance, pour basculer entre eux.';

  @override
  String get settingRemoteAdminUrlTitle => 'URL d\'administration';

  @override
  String get settingRemoteAdminUrlDescription =>
      'Adresse que les autres kiosques ouvrent dans Changer de kiosque pour atteindre celui-ci, par exemple le nom d\'un proxy inverse. Laissez vide pour utiliser son adresse réseau.';

  @override
  String get deviceAdminUrlInvalid =>
      'Saisissez une adresse valide, par exemple https://kiosk.example.com';

  @override
  String get deviceAdminUrlPath =>
      'Saisissez uniquement l\'adresse, sans chemin. Exemple : https://kiosk.example.com';

  @override
  String get deviceRemotePage => 'Administration à distance';

  @override
  String get deviceAdminAddress => 'Adresse d\'administration';

  @override
  String get deviceAdminAddressHelp =>
      'Ouvrez cette adresse dans un navigateur sur votre ordinateur.';

  @override
  String get deviceByName => 'Par nom';

  @override
  String get deviceByNameHelp =>
      'La même adresse par nom d\'hôte, sur les réseaux qui résolvent les noms .local.';

  @override
  String get deviceByCertificateNameHelp =>
      'La même adresse par le nom de son certificat.';

  @override
  String get devicePasswordNeeded =>
      'Définissez un mot de passe d\'administration ci-dessous pour démarrer le serveur.';

  @override
  String get deviceServerStopped =>
      'Le serveur n\'est pas en cours d\'exécution.';

  @override
  String devicePortError(String port, String error) {
    return 'Impossible d\'écouter sur le port $port : $error';
  }

  @override
  String get settingRemoteTlsTitle => 'Utiliser HTTPS';

  @override
  String get settingRemoteTlsDescription =>
      'Chiffre l’administration à distance, l’API et les connexions WebSocket. Votre navigateur pourra vous demander d’accepter le certificat de l’appareil.';

  @override
  String get settingServiceCpuAwakeTitle =>
      'Maintenir le CPU actif lorsque l\'écran est éteint';

  @override
  String get settingServiceCpuAwakeDescription =>
      'Maintient un verrou de réveil lorsque l\'écran est éteint afin que les connexions et les minuteries continuent de fonctionner à l\'heure. Consomme de la batterie sur une tablette débranchée.';

  @override
  String get deviceServicePage => 'Kiosk Satellite Service';

  @override
  String get deviceKeepingRunning => 'Ce qui le maintient actif';

  @override
  String get deviceService => 'Service';

  @override
  String get deviceStopped => 'Arrêté';

  @override
  String get deviceStoppedSentence => 'Arrêté.';

  @override
  String get deviceRunning => 'En cours d\'exécution';

  @override
  String get deviceRunningSentence => 'En cours d\'exécution.';

  @override
  String get deviceRunningBackground =>
      'En cours d\'exécution sans l\'exemption de premier plan.';

  @override
  String get deviceServiceTypes => 'Types de service au premier plan';

  @override
  String get deviceServiceTypesHelp =>
      'Ce que le service déclare à Android pour les fonctionnalités qu\'il maintient.';

  @override
  String get deviceNoneDeclared => 'Aucun type déclaré.';

  @override
  String get deviceNone => 'aucun';

  @override
  String get deviceCpuLock => 'Verrou de réveil du CPU';

  @override
  String get deviceCpuOff =>
      'Désactivé : le paramètre ci-dessous est désactivé.';

  @override
  String get deviceCpuHeld => 'Maintenu : l\'écran est éteint.';

  @override
  String get deviceCpuReleased => 'Libéré tant que l\'écran est allumé.';

  @override
  String get deviceNotHeld => 'Non maintenu.';

  @override
  String get deviceHeld => 'Maintenu';

  @override
  String get deviceReleased => 'Libéré';

  @override
  String get deviceWifiLock => 'Verrou Wi-Fi';

  @override
  String get deviceWifiHeld =>
      'Maintenu : la radio reste hors mode économie d\'énergie.';

  @override
  String get deviceWifiHelp =>
      'Maintient la radio hors mode économie d\'énergie pendant l\'extinction de l\'écran.';

  @override
  String get deviceNotification => 'Notification';

  @override
  String get deviceNotificationHidden =>
      'Masquée : les notifications sont désactivées pour l\'application. Le service s\'exécute malgré tout.';

  @override
  String get deviceNotificationShown =>
      'Affichée dans le panneau de notifications tant que le service s\'exécute.';

  @override
  String get deviceHidden => 'Masquée';

  @override
  String get deviceShown => 'Affichée';

  @override
  String get deviceReasonHa => 'Connexion Home Assistant';

  @override
  String get deviceReasonHaHelp =>
      'Maintient ouverte la session du tableau de bord et son websocket tant que l\'écran est éteint.';

  @override
  String get deviceReasonListening => 'Écoute en arrière-plan';

  @override
  String get deviceReasonListeningHelp =>
      'Maintient le moteur de mot de réveil et son microphone actifs derrière d\'autres applications.';

  @override
  String get deviceReasonRtsp => 'Audio microphone RTSP';

  @override
  String get deviceReasonRtspHelp =>
      'Maintient le flux du microphone disponible pour les spectateurs RTSP connectés.';

  @override
  String get deviceReasonEspHome => 'Serveur ESPHome';

  @override
  String get deviceReasonEspHomeHelp =>
      'Maintient le serveur API ESPHome disponible pour Home Assistant.';

  @override
  String get deviceReasonRemote => 'Administration à distance';

  @override
  String get deviceReasonRemoteHelp =>
      'Maintient le serveur web d\'administration disponible.';

  @override
  String get deviceReasonProtections => 'Protections du kiosque';

  @override
  String get deviceReasonProtectionsHelp =>
      'Relance le kiosque lorsqu\'il est fermé depuis les applications récentes ou qu\'il plante.';

  @override
  String get deviceReasonBluetooth => 'Proxy Bluetooth';

  @override
  String get deviceReasonBluetoothHelp =>
      'Maintient la recherche Bluetooth active pendant que l\'application n\'est pas à l\'écran.';

  @override
  String get deviceReasonLocation => 'Capteurs de localisation';

  @override
  String get deviceReasonLocationHelp =>
      'Maintient l\'arrivée des positions GPS tant que l\'écran est éteint ou qu\'une autre application est au premier plan.';

  @override
  String get deviceReasonPerson => 'Détection de présence';

  @override
  String get deviceReasonPersonHelp =>
      'Continue de lire le capteur de présence de l\'appareil pendant qu\'une autre application est au premier plan.';

  @override
  String get deviceReasonCameraHelp =>
      'Maintient la caméra utilisable après l\'extinction de l\'écran, pour la détection de mouvement et de visage.';

  @override
  String deviceServiceStopped(String error) {
    return 'Arrêté : $error';
  }

  @override
  String deviceServiceRunning(String uptime) {
    return 'En cours d\'exécution depuis $uptime.';
  }

  @override
  String get settingShizukuInstallUpdatesTitle =>
      'Installer les mises à jour via Shizuku';

  @override
  String get settingShizukuInstallUpdatesDescription =>
      'Installer les mises à jour de Kiosk Satellite sans confirmation sur l\'appareil. Shizuku doit être en cours d\'exécution et autorisé.';

  @override
  String get deviceShizukuAccess => 'Accès Shizuku';

  @override
  String get deviceShizukuCheck => 'Vérification de la disponibilité';

  @override
  String get deviceShizukuRoot => 'Connecté avec un accès root';

  @override
  String get deviceShizukuShell => 'Connecté avec un accès shell';

  @override
  String get deviceShizukuGrant =>
      'Appuyez pour autoriser l\'accès. Approuvez la demande sur ce kiosque.';

  @override
  String get deviceShizukuGrantRemote =>
      'Autorisez l\'accès et approuvez la demande sur ce kiosque.';

  @override
  String get deviceShizukuDenied =>
      'Autorisez Kiosk Satellite dans l\'application Shizuku.';

  @override
  String get deviceShizukuUnsupported =>
      'Shizuku 13 ou une version ultérieure est requis.';

  @override
  String get deviceShizukuStart => 'Démarrez Shizuku sur cet appareil.';

  @override
  String get deviceShizukuTest => 'Tester la connexion';

  @override
  String get deviceShizukuTestHelp =>
      'Lire l\'identité du processus sans modifier l\'appareil.';

  @override
  String get deviceShizukuTestTitle => 'Test de connexion';

  @override
  String get deviceShizukuTestFailed =>
      'Shizuku n\'a pas pu terminer le test de connexion.';

  @override
  String get deviceShizukuAlreadyGranted =>
      'Toutes les autorisations sont déjà accordées.';

  @override
  String get deviceShizukuConfirmed =>
      'Android a confirmé les autorisations demandées.';

  @override
  String get deviceShizukuResults => 'Résultats des autorisations';

  @override
  String get deviceShizukuGrantAll => 'Accorder toutes les autorisations';

  @override
  String get deviceShizukuGrantAllHelp =>
      'Accorde toutes les autorisations utilisées par KS, y compris pour les fonctionnalités actuellement désactivées.';

  @override
  String get deviceShizukuSetup => 'Configurer Shizuku';

  @override
  String get deviceShizukuSetupHelp =>
      'Lire les instructions d\'installation et de démarrage.';

  @override
  String get deviceShizukuLifetime =>
      'Shizuku démarré via ADB doit être relancé après chaque redémarrage de l\'appareil. L\'accès shell ne fournit pas les autorisations root.';

  @override
  String get deviceShizukuFailed => 'Échec de la demande Shizuku';

  @override
  String get deviceShizukuApprove => 'Approuvez la demande sur le kiosque.';

  @override
  String deviceShizukuTestOk(String access) {
    return 'Shizuku a exécuté avec succès une commande avec un accès $access.';
  }

  @override
  String get shizukuPermissionUnconfirmed =>
      'Android n\'a pas confirmé cette autorisation. Vérifiez le Gestionnaire d\'autorisations sur l\'appareil.';

  @override
  String get shizukuPermissionReadFailed =>
      'Impossible de lire les autorisations actuelles. Réessayez.';

  @override
  String get shizukuRestartTimedOut => 'La commande de redémarrage a expiré';

  @override
  String get shizukuRestartRefused => 'Android a refusé le redémarrage';

  @override
  String get shizukuCommandTimedOut => 'La commande a expiré';

  @override
  String get shizukuRequestRejected => 'Android a rejeté la demande';

  @override
  String get deviceDisconnectedError => 'Appareil déconnecté';

  @override
  String get deviceResponseTimedOut => 'La réponse de l\'appareil a expiré';

  @override
  String get deviceRequestAborted => 'Demande interrompue';

  @override
  String get shizukuActionBusy =>
      'Une action Shizuku sur l\'appareil est déjà en cours';

  @override
  String get shizukuGrantFirst => 'Autorisez d\'abord l\'accès à Shizuku';

  @override
  String get shizukuNoResponse => 'La commande Shizuku n\'a pas répondu';

  @override
  String get shizukuCommandFailed => 'Échec de la commande Shizuku';

  @override
  String get shizukuStartRequired =>
      'Démarrez Shizuku 13 ou une version ultérieure et autorisez Kiosk Satellite dans Shizuku';

  @override
  String get shizukuConnectionFailed => 'Échec de la connexion Shizuku';

  @override
  String get shizukuHelperNotConnected =>
      'L\'assistant Shizuku ne s\'est pas connecté';

  @override
  String get shizukuHelperUnavailable =>
      'L\'assistant Shizuku n\'est pas disponible';

  @override
  String get tlsTLS => 'TLS';

  @override
  String get tlsConnectionEncryptionAndCertificates =>
      'Chiffrement des connexions et certificats';

  @override
  String get tlsCertificateType => 'Type de certificat';

  @override
  String get tlsImported => 'Importé';

  @override
  String get tlsSelfSigned => 'Autosigné';

  @override
  String get tlsExpires => 'Expire le';

  @override
  String get tlsSHA256Fingerprint => 'Empreinte SHA-256';

  @override
  String get tlsCertificateExpiredRenewOrImportAReplacement =>
      'Le certificat a expiré. Renouvelez-le ou importez-en un nouveau.';

  @override
  String get tlsCopyPublicCertificate => 'Copier le certificat public';

  @override
  String get tlsDownloadPublicCertificate => 'Télécharger le certificat public';

  @override
  String get tlsUseThisCertificateInBrowsersAndStreamingClients =>
      'Utilisez ce certificat dans les navigateurs et les clients de streaming.';

  @override
  String get tlsRenewCertificate => 'Renouveler le certificat';

  @override
  String get tlsKeepTheCurrentPrivateKeyAndUpdateTheCertificateDates =>
      'Conserve la clé privée actuelle et met à jour les dates de validité du certificat.';

  @override
  String get tlsImportCertificate => 'Importer un certificat';

  @override
  String get tlsUseACertificateIssuedForThisDevice =>
      'Utilisez un certificat émis pour cet appareil.';

  @override
  String get tlsReplaceCertificate => 'Remplacer le certificat';

  @override
  String get tlsGenerateANewPrivateKeyAndSelfSignedCertificate =>
      'Génère une nouvelle clé privée et un certificat autosigné.';

  @override
  String
  get tlsGenerateANewPrivateKeyAndCertificateActiveEncryptedConnectionsWillCloseBrowsersMayAskYouToAcceptTheNewCertificate =>
      'Générer une nouvelle clé privée et un nouveau certificat ? Les connexions chiffrées actives seront fermées. Les navigateurs pourront vous demander d’accepter le nouveau certificat.';

  @override
  String
  get tlsPasteThePEMCertificateChainAndItsUnencryptedPrivateKeyTheyAreValidatedBeforeReplacingTheCurrentCertificate =>
      'Collez la chaîne de certificats PEM et sa clé privée non chiffrée. Elles seront vérifiées avant de remplacer le certificat actuel.';

  @override
  String get tlsCertificateChainPEM => 'Chaîne de certificats (PEM)';

  @override
  String get tlsPrivateKeyPEM => 'Clé privée (PEM)';

  @override
  String get tlsThisFieldIsRequired => 'Ce champ est obligatoire.';

  @override
  String get tlsReplace => 'Remplacer';

  @override
  String get tlsRenew => 'Renouveler';

  @override
  String get tlsEnableHTTPSBeforeImportingAPrivateKeyRemotely =>
      'Activez HTTPS avant d’importer une clé privée à distance.';

  @override
  String get tlsCertificateOperationFailed =>
      'L’opération sur le certificat a échoué.';

  @override
  String get tlsChangeConnectionProtocol => 'Changer le protocole de connexion';

  @override
  String get tlsConnectionProtocolHelp =>
      'La connexion à distance actuelle sera fermée. Reconnectez-vous avec l’adresse ci-dessous. Vous devrez peut-être vous identifier à nouveau.';

  @override
  String get tlsConfirm => 'Confirmer';

  @override
  String get tlsCertificateManagement => 'Gestion des certificats';

  @override
  String get tlsServerCertificateRequired =>
      'Utilisez un certificat de serveur, pas un certificat d’autorité de certification.';

  @override
  String get tlsServerAuthenticationRequired =>
      'Le certificat n’autorise pas l’authentification du serveur.';

  @override
  String get tlsKeyAlgorithmRequired => 'Utilisez une clé privée EC ou RSA.';

  @override
  String get tlsKeyMismatch =>
      'Le certificat et la clé privée ne correspondent pas.';

  @override
  String get tlsMaterialTooLarge =>
      'Le certificat ou la clé est trop volumineux.';

  @override
  String get tlsPemCertificatesRequired => 'Des certificats PEM sont attendus.';

  @override
  String get tlsCertificateMissing => 'Aucun certificat trouvé.';

  @override
  String get tlsUnencryptedKeyRequired =>
      'Utilisez une clé privée PEM non chiffrée.';

  @override
  String get tlsHostnameRequired =>
      'Un nom d’hôte ou une adresse IP est nécessaire.';

  @override
  String get tlsIssuerRenewalRequired =>
      'Importez un certificat renouvelé par son émetteur.';

  @override
  String get tlsStoredIdentityDamaged =>
      'L’identité TLS enregistrée est endommagée.';

  @override
  String get tlsExpiredCertificate =>
      'Le certificat TLS a expiré. Renouvelez-le ou importez-en un nouveau.';

  @override
  String get deviceHelperPage => 'Assistant de mise à jour optionnel';

  @override
  String get deviceHelperStatus => 'État de l\'assistant';

  @override
  String get deviceHelperError =>
      'Impossible de vérifier l\'assistant de mise à jour.';

  @override
  String get deviceHelperUnneeded =>
      'Android peut désormais installer les mises à jour silencieusement. L\'assistant n\'est pas nécessaire.';

  @override
  String get deviceHelperIntro =>
      'Cet appareil nécessite actuellement une confirmation à l\'écran pour installer les mises à jour via Android. L\'assistant optionnel permet à Kiosk Satellite d\'installer les mises à jour sans confirmation.';

  @override
  String get deviceHelperBusy => 'Installation d\'une mise à jour en cours.';

  @override
  String get deviceHelperReady =>
      'Prêt. Les mises à jour s\'installent sans confirmation.';

  @override
  String get deviceHelperUnavailable =>
      'Indisponible. Démarrez l\'assistant via ADB pour activer les mises à jour sans confirmation.';

  @override
  String get deviceHelperLifetime =>
      'L\'assistant survit aux redémarrages et mises à jour de l\'application, mais s\'arrête après un redémarrage de l\'appareil. Exécutez la commande depuis un ordinateur avec ADB pour le redémarrer. L\'ordinateur peut ensuite être déconnecté.';

  @override
  String get deviceHelperStart => 'Démarrer via ADB';

  @override
  String get deviceHelperGuide => 'Guide de configuration';

  @override
  String get deviceHelperGuideHelp =>
      'Lisez les instructions et prérequis de l\'assistant de mise à jour.';

  @override
  String get settingUpdateSourceTitle => 'Source des mises à jour';

  @override
  String get settingUpdateSourceDescription =>
      'Où l\'application recherche les nouvelles versions.';

  @override
  String get settingUpdateSourceUrlTitle => 'URL du dépôt';

  @override
  String get settingUpdateSourceUrlDescription =>
      'Un dossier sur un serveur web accessible par le kiosque, contenant releases.json et les APK des versions.';

  @override
  String get deviceUpdatesPage => 'Mises à jour';

  @override
  String get deviceUpdateGithub => 'Dépôt GitHub';

  @override
  String get deviceUpdateCustom => 'Dépôt personnalisé';

  @override
  String get deviceUpdateGuide => 'Guide du dépôt personnalisé';

  @override
  String get deviceUpdateGuideHelp =>
      'Comment héberger le fichier des versions et les APK sur votre propre réseau.';

  @override
  String get deviceInstallFile => 'Installer depuis un fichier';

  @override
  String get deviceInstallFileHelp =>
      'Envoyez un APK de Kiosk Satellite depuis un ordinateur via l\'administration à distance, sur cette même page. Pour un kiosque qui ne peut pas atteindre GitHub ou un dépôt personnalisé.';

  @override
  String get deviceInstallFileRemoteHelp =>
      'Envoyez un APK de Kiosk Satellite depuis cet ordinateur et installez-le. Pour un kiosque qui ne peut pas atteindre GitHub ou un dépôt personnalisé.';

  @override
  String get deviceUploadedApk => 'APK envoyé';

  @override
  String get deviceInstalling => 'Installation…';

  @override
  String get deviceDeviceNoAnswer => 'L\'appareil n\'a pas répondu.';

  @override
  String get deviceInstallFailed =>
      'Échec de la mise à jour. Consultez les journaux de l\'appareil.';

  @override
  String get deviceConfirmTablet => 'Confirmer sur l\'écran de la tablette';

  @override
  String deviceUploadedVersion(String version, String build, String size) {
    return 'La version $version (build $build, $size Mo) est sur l\'appareil, en attente d\'installation.';
  }

  @override
  String deviceInstallVersion(String version) {
    return 'Installer la version $version';
  }

  @override
  String deviceHttpError(String code) {
    return 'L\'appareil a répondu HTTP $code.';
  }

  @override
  String get deviceUploadFailed => 'L\'envoi a échoué.';

  @override
  String get deviceInstallFleet => 'Installer sur la flotte';

  @override
  String get deviceSendingFleet => 'Envoi à la flotte…';

  @override
  String get deviceSameBuild => 'Le kiosque exécute déjà ce build.';

  @override
  String get deviceInstallConfirmation =>
      'L\'installation doit être confirmée sur l\'écran de la tablette, sauf si le kiosque installe silencieusement.';

  @override
  String get deviceSelfLast => 'Ce kiosque s\'installe en dernier.';

  @override
  String get deviceUpdatingFleet => 'Mise à jour de la flotte';

  @override
  String deviceUploading(String percent) {
    return 'Envoi… $percent %';
  }

  @override
  String deviceUploadedDetails(String version, String build, String size) {
    return 'L\'APK envoyé est la version $version (build $build, $size Mo).';
  }

  @override
  String deviceCurrentBuild(String version, String build) {
    return 'Le kiosque exécute $version (build $build).';
  }

  @override
  String deviceSendingTo(String name, String percent) {
    return 'Envoi à $name… $percent %';
  }

  @override
  String deviceInstallingOn(String name) {
    return 'Installation sur $name…';
  }

  @override
  String deviceInstallingNames(String names) {
    return '$names en cours d\'installation.';
  }

  @override
  String get deviceUpdateUrlInvalid =>
      'Saisissez l\'URL du dossier, par exemple http://nas.local/kiosk-satellite';

  @override
  String get deviceUpdateUrlPath =>
      'Saisissez uniquement l\'URL du dossier, sans rien après le chemin. Exemple : http://nas.local/kiosk-satellite';

  @override
  String get updateDownloadBusy =>
      'Un téléchargement est en cours. Attendez qu\'il se termine.';

  @override
  String get updateInstallBusy =>
      'Une installation est en cours. Attendez qu\'elle se termine.';

  @override
  String get updateNoAvailable => 'Aucune mise à jour disponible.';

  @override
  String get updateNoUploaded => 'Aucun APK envoyé n\'est en attente.';

  @override
  String get updateUploadEmpty => 'L\'envoi était vide.';

  @override
  String get updateInvalidApk => 'Ce fichier n\'est pas un APK Android.';

  @override
  String get updateUploadedGone =>
      'L\'APK envoyé a disparu. Envoyez-le à nouveau.';

  @override
  String get updateShizukuInstallerFailed =>
      'Shizuku n\'a pas pu installer la mise à jour. Le programme d\'installation avec confirmation n\'a pas été ouvert.';

  @override
  String updateUploadSpace(String size, String required, String free) {
    return 'Espace libre insuffisant : l\'APK fait $size Mo et l\'installation nécessite environ $required Mo, mais l\'appareil dispose de $free Mo libres.';
  }

  @override
  String updateUploadInterrupted(String size, String error) {
    return 'L\'envoi a été interrompu après $size Mo : $error';
  }

  @override
  String updateUploadEarly(String received, String expected) {
    return 'L\'envoi s\'est terminé prématurément : $received sur $expected Mo reçus.';
  }

  @override
  String updateWrongPackage(String package, String expected) {
    return 'L\'APK est $package, pas Kiosk Satellite ($expected).';
  }

  @override
  String updateOlderBuild(
    String version,
    String build,
    String currentVersion,
    String currentBuild,
  ) {
    return 'L\'APK est la version $version (build $build), antérieure à la version en cours d\'exécution $currentVersion (build $currentBuild). Les installations d\'une version antérieure sont refusées : Android ne les accepterait pas non plus.';
  }

  @override
  String updateDownloadHttpFailed(String status) {
    return 'Échec du téléchargement (HTTP $status).';
  }

  @override
  String updateDownloadStalled(String seconds) {
    return 'Le téléchargement s\'est bloqué : aucune donnée reçue depuis $seconds secondes.';
  }

  @override
  String deviceUpdateFailedDetail(String error) {
    return 'Échec de la mise à jour : $error';
  }

  @override
  String deviceInstallFailedDetail(String error) {
    return 'Échec de l\'installation : $error';
  }

  @override
  String get updateAnotherPackage => 'un autre package';

  @override
  String get deviceKioskSatelliteUpdates => 'Mises à jour de Kiosk Satellite';

  @override
  String get deviceAndroidSystemUpdates => 'Mises à jour système Android';

  @override
  String get settingAndroidUpdatePolicyTitle =>
      'Installer les mises à jour Android';

  @override
  String get settingAndroidUpdatePolicyDescription =>
      'Mises à jour d\'Android fournies par le fabricant de l\'appareil, comme Google ou Samsung. Le mode kiosque masque l\'invite de redémarrage qui les installe.';

  @override
  String get deviceAndroidUpdateAsk => 'Demander sur l\'appareil';

  @override
  String get deviceAndroidUpdateAutomatic => 'Immédiatement';

  @override
  String get deviceAndroidUpdateWindowed => 'Dans une plage horaire';

  @override
  String get settingAndroidUpdateWindowStartTitle => 'Installer à partir de';

  @override
  String get settingAndroidUpdateWindowStartDescription =>
      'Heure locale de début de la plage quotidienne d\'installation et de redémarrage.';

  @override
  String get settingAndroidUpdateWindowEndTitle => 'Installer jusqu\'à';

  @override
  String get settingAndroidUpdateWindowEndDescription =>
      'Heure locale de fin de la plage. Une plage qui passe minuit se termine le lendemain.';

  @override
  String get settingUiLanguageTitle => 'Langue';

  @override
  String get settingUiLanguageDescription =>
      'Langue de Kiosk Satellite et de l\'administration à distance. Home Assistant conserve sa propre langue.';

  @override
  String get settingUiThemeTitle => 'Thème de l\'application';

  @override
  String get settingUiThemeDescription =>
      'Clair ou sombre pour les écrans propres de l\'application : menu, paramètres, boîtes de dialogue. « Système » suit le paramètre Android.';

  @override
  String get settingUiScaleTitle => 'Mise à l\'échelle de l\'interface';

  @override
  String get settingUiScaleDescription =>
      'Taille des écrans propres de l\'application : menu, paramètres, boîtes de dialogue. Pour les écrans à haute densité. Le contenu web conserve sa taille.';

  @override
  String get deviceUserInterface => 'Interface utilisateur';

  @override
  String get deviceThemeDark => 'Sombre';

  @override
  String get deviceThemeLight => 'Clair';

  @override
  String get deviceThemeSystem => 'Système';

  @override
  String get settingUiToastsHiddenTitle =>
      'Afficher les messages contextuels du système';

  @override
  String get settingUiToastsHiddenDescription =>
      'Choisissez les messages contextuels affichés par-dessus le tableau de bord. Les messages dans Paramètres s\'affichent toujours.';

  @override
  String get deviceToastsAll => 'Tous';

  @override
  String get deviceToastsNone => 'Aucun';

  @override
  String get deviceToastBack => 'Indications du bouton Retour';

  @override
  String get deviceToastGestures => 'Actions des gestes';

  @override
  String get deviceToastHoldMode => 'Mode maintien';

  @override
  String get deviceToastLinks => 'Liens du tableau de bord';

  @override
  String get deviceToastDownloads => 'Téléchargements';

  @override
  String get deviceToastNetwork => 'État du réseau';

  @override
  String get deviceToastUpdates => 'Recherche de mises à jour';

  @override
  String get deviceToastVoice => 'Avis de Voice Satellite';

  @override
  String get deviceToastTimers => 'Minuteurs';

  @override
  String get deviceToastAlarms => 'Alarmes';

  @override
  String get deviceToastMusicLibrary => 'Bibliothèque musicale';

  @override
  String get deviceToastIntercom => 'Interphone';

  @override
  String get deviceToastAppLauncher => 'Lanceur d\'applications';

  @override
  String get deviceToastPlugins => 'Actions des plugins';

  @override
  String get settingUiDrawerItemsTitle => 'Éléments du menu latéral';

  @override
  String get settingUiDrawerItemsDescription =>
      'Choisissez les éléments affichés dans le menu latéral et leur ordre.';

  @override
  String get settingShowInKioskMenuTitle => 'Afficher dans le menu du kiosque';

  @override
  String get settingDlnaEnabledTitle => 'Activer le récepteur DLNA';

  @override
  String get settingDlnaEnabledDescription =>
      'Afficher des images et lire des médias envoyés depuis Home Assistant ou toute application DLNA. L\'appareil apparaît comme un lecteur multimédia nommé d\'après le nom de l\'appareil.';

  @override
  String get settingDlnaAudioBackgroundTitle =>
      'Garder l\'audio en arrière-plan';

  @override
  String get settingDlnaAudioBackgroundDescription =>
      'L\'audio envoyé est lu sans prendre le contrôle de l\'écran.';

  @override
  String get settingDlnaPortTitle => 'Port du serveur';

  @override
  String get settingDlnaPortDescription =>
      'Le port sur lequel le récepteur fonctionne, renseigné à son démarrage. Modifiez-le pour déplacer le récepteur, ou effacez-le pour le laisser en choisir un autre.';

  @override
  String get settingDlnaPortPlaceholder => 'Défini au démarrage du récepteur';

  @override
  String get settingEsphomeRealMacTitle =>
      'Utiliser l\'adresse MAC Wi-Fi réelle';

  @override
  String get settingEsphomeRealMacDescription =>
      'Home Assistant relie ce kiosque au même appareil que vos intégrations réseau suivent déjà. Modifier ceci crée un nouvel appareil ESPHome dans Home Assistant.';

  @override
  String get settingEsphomeMacOverrideTitle =>
      'Utiliser une adresse MAC Wi-Fi personnalisée';

  @override
  String get settingEsphomeMacOverrideDescription =>
      'Comme l\'adresse MAC ne peut pas être déterminée, vous pouvez utiliser ce champ pour saisir la vôtre. Modifier ceci crée un nouvel appareil ESPHome dans Home Assistant.';

  @override
  String get esphomeAdvanced => 'Paramètres avancés';

  @override
  String get esphomeAdvancedHelp => 'Adresse MAC Wi-Fi réelle ou personnalisée';

  @override
  String get esphomeMacInvalid => 'Saisissez une adresse MAC valide.';

  @override
  String esphomeMacHardware(String mac) {
    return 'Adresse signalée : $mac.';
  }

  @override
  String esphomeMacManual(String mac) {
    return 'Adresse signalée : $mac, saisie ci-dessous.';
  }

  @override
  String get esphomeMacUnavailable =>
      'Android ne révélera pas l\'adresse matérielle de cet appareil.';

  @override
  String get settingAnnouncementsEnabledTitle => 'Activer les annonces';

  @override
  String get settingAnnouncementsEnabledDescription =>
      'Lire les annonces que Home Assistant envoie avec l\'action announce.';

  @override
  String get esphomeTtsSection => 'Synthèse vocale';

  @override
  String get settingAnnouncementsTtsEngineTitle => 'Moteur de synthèse vocale';

  @override
  String get settingAnnouncementsTtsEngineDescription =>
      'L\'entité de synthèse vocale de Home Assistant qui prononce les annonces.';

  @override
  String get settingAnnouncementsTtsLanguageTitle => 'Langue';

  @override
  String get settingAnnouncementsTtsLanguageDescription =>
      'La langue dans laquelle les annonces sont prononcées.';

  @override
  String get settingAnnouncementsTtsVoiceTitle => 'Voix';

  @override
  String get settingAnnouncementsTtsVoiceDescription =>
      'La voix qui prononce les annonces.';

  @override
  String get esphomeTtsFirst => 'Premier disponible';

  @override
  String get esphomeTtsDefault => 'Par défaut';

  @override
  String get settingAnnouncementsChimeTitle => 'Carillon en premier';

  @override
  String get settingAnnouncementsChimeDescription =>
      'Jouer un carillon avant l\'annonce.';

  @override
  String get settingAnnouncementsChimeFileTitle => 'Son du carillon';

  @override
  String get settingAnnouncementsChimeFileDescription =>
      'Joué aussi fort que l\'annonce.';

  @override
  String get esphomeAnnouncements => 'Annonces';

  @override
  String get esphomeAnnouncementsHelp =>
      'Annonces vocales depuis Home Assistant';

  @override
  String get esphomeChime => 'Carillon';

  @override
  String get esphomeTtsUnavailable => 'Impossible de joindre Home Assistant';

  @override
  String get esphomeTtsNoVoices => 'Aucune voix à choisir';

  @override
  String get settingBtproxyEnabledTitle => 'Activer le proxy Bluetooth';

  @override
  String get settingBtproxyEnabledDescription =>
      'Relayer les appareils Bluetooth à proximité vers Home Assistant.';

  @override
  String get settingBtproxyScanDutyTitle => 'Intensité de recherche';

  @override
  String get settingBtproxyScanDutyDescription =>
      'Part du temps pendant laquelle la radio écoute. Une valeur plus basse réduit l\'usage du CPU ; les appareils qui s\'annoncent rarement mettent plus de temps à apparaître.';

  @override
  String get settingBtproxyScreenOffScanTitle =>
      'Continuer la recherche écran éteint';

  @override
  String get settingBtproxyScreenOffScanDescription =>
      'À activer si le proxy cesse de relayer quand l\'écran est éteint. Utilise plus de CPU.';

  @override
  String get settingBtproxyDeviceMacTitle =>
      'Utiliser l\'adresse MAC de l\'appareil pour le Bluetooth';

  @override
  String get settingBtproxyDeviceMacDescription =>
      'Permet aux intégrations comme Bermuda d\'associer ce proxy à son appareil. Modifie l\'adresse du proxy dans Home Assistant.';

  @override
  String get settingBtproxyConnectionsTitle =>
      'Autoriser les connexions d\'appareils';

  @override
  String get settingBtproxyConnectionsDescription =>
      'Home Assistant peut se connecter aux appareils Bluetooth via ce proxy.';

  @override
  String get settingBtproxyMacLookupTitle =>
      'Rechercher les fabricants d\'appareils en ligne';

  @override
  String get settingBtproxyMacLookupDescription =>
      'Identifie les appareils à proximité inconnus grâce au préfixe de leur adresse matérielle, via api.macvendors.com. Seul le préfixe fabricant de 3 octets est envoyé, une fois par fabricant ; rien d\'autre ne quitte l\'appareil.';

  @override
  String get settingBtproxyNearbySortTitle => 'Trier par';

  @override
  String get settingBtproxyNearbySortDescription =>
      'L\'ordre de la liste des appareils à proximité ci-dessous.';

  @override
  String get settingBtproxyMinConnectRssiTitle =>
      'Signal minimum pour les connexions';

  @override
  String get settingBtproxyMinConnectRssiDescription =>
      'Refuser les connexions d\'appareils dont le signal est plus faible que cette valeur, afin qu\'un proxy plus proche s\'en charge.';

  @override
  String get esphomeOptionContinuous => 'Continu';

  @override
  String get esphomeOptionBalanced => 'Équilibré';

  @override
  String get esphomeOptionLowPower => 'Faible consommation';

  @override
  String get esphomeOptionLastSeen => 'Dernière détection';

  @override
  String get esphomeOptionName => 'Nom';

  @override
  String get esphomeOptionMacAddress => 'Adresse MAC';

  @override
  String get esphomeOptionSignalStrength => 'Force du signal';

  @override
  String get esphomeOptionNoLimit => 'Aucune limite';

  @override
  String get esphomeOption70DbmSameRoom => '-70 dBm (même pièce)';

  @override
  String get esphomeOption80Dbm => '-80 dBm';

  @override
  String get esphomeOption85Dbm => '-85 dBm';

  @override
  String get esphomeOption90DbmEdgeOfRange => '-90 dBm (limite de portée)';

  @override
  String get esphomeBluetooth => 'Proxy Bluetooth';

  @override
  String get esphomeBluetoothHelp =>
      'Relayer les appareils Bluetooth à proximité vers Home Assistant';

  @override
  String get esphomeBluetoothOff =>
      'Le Bluetooth est désactivé. Activez-le pour utiliser le proxy.';

  @override
  String get esphomeBluetoothUnsupported =>
      'Non disponible sur cet appareil : il n\'a pas de Bluetooth.';

  @override
  String get esphomeBluetoothBuildUnsupported =>
      'Non disponible sur cet appareil : son build Android ne prend pas en charge le Bluetooth LE.';

  @override
  String get esphomeIdentityBthome => 'Capteur BTHome';

  @override
  String get esphomeIdentityXiaomi => 'Capteur Xiaomi';

  @override
  String get esphomeIdentityQingping => 'Capteur Qingping';

  @override
  String get esphomeIdentityGoogleNest => 'Appareil Google/Nest';

  @override
  String get esphomeIdentityEddystone => 'Balise Eddystone';

  @override
  String get esphomeIdentityGoogleFastPair => 'Appareil Google Fast Pair';

  @override
  String get esphomeIdentityAppleFindMy => 'Appareil Apple Localiser';

  @override
  String get esphomeIdentityExposure =>
      'Notification d\'exposition (téléphone)';

  @override
  String get esphomeIdentityAugustYale => 'Serrure August/Yale';

  @override
  String get esphomeIdentityAmazon => 'Appareil Amazon';

  @override
  String get esphomeIdentityTile => 'Traceur Tile';

  @override
  String get esphomeIdentityInput =>
      'Périphérique d\'entrée (télécommande/clavier)';

  @override
  String get esphomeIdentityHeartRate => 'Capteur de fréquence cardiaque';

  @override
  String get esphomeIdentityEnvironmental => 'Capteur environnemental';

  @override
  String get esphomeIdentityApple => 'Appareil Apple';

  @override
  String get esphomeIdentityWindows => 'PC Windows';

  @override
  String get esphomeIdentitySamsung => 'Appareil Samsung';

  @override
  String get esphomeIdentityGoogle => 'Appareil Google';

  @override
  String get esphomeIdentityUnknown => 'Appareil inconnu';

  @override
  String esphomeIdentityVendor(String vendor) {
    return 'Appareil $vendor';
  }

  @override
  String get esphomeNearby => 'Appareils à proximité';

  @override
  String get esphomeNearbySearch =>
      'Les appareils Bluetooth que ce kiosque détecte, avec leur nom quand il est connu.';

  @override
  String get esphomeNearbyEmpty => 'Rien détecté pour l\'instant.';

  @override
  String get esphomeNearbyWaiting =>
      'Rien détecté pour l\'instant. Les appareils apparaissent ici une fois que le proxy a commencé sa recherche.';

  @override
  String get esphomeRotating => '(adresse changeante)';

  @override
  String esphomeNearbyCount(String count, String total) {
    return 'Affichage des $count premiers sur $total.';
  }

  @override
  String esphomeSlots(String count) {
    return 'Jusqu\'à $count appareils peuvent être connectés simultanément via ce proxy. Home Assistant achemine les appareils supplémentaires via d\'autres proxys.';
  }

  @override
  String esphomeSecondsAgo(String count) {
    return 'il y a $count s';
  }

  @override
  String esphomeMinutesAgo(String count) {
    return 'il y a $count min';
  }

  @override
  String esphomeHoursAgo(String count) {
    return 'il y a $count h';
  }

  @override
  String get settingLocationEnabledTitle => 'Signaler la position';

  @override
  String get settingLocationEnabledDescription =>
      'Lire la position GPS et la fournir à Home Assistant sous forme de capteurs latitude, longitude, précision, altitude et vitesse. Activer ou désactiver ceci réenregistre l\'appareil ESPHome.';

  @override
  String get settingLocationIntervalTitle => 'Intervalle de mise à jour';

  @override
  String get settingLocationIntervalDescription =>
      'Secondes entre les relevés de position.';

  @override
  String get esphomeGps => 'Capteur GPS';

  @override
  String get esphomeGpsHelp =>
      'Exposer les données du capteur GPS à Home Assistant';

  @override
  String get esphomeLocationOff => 'Désactivé.';

  @override
  String get esphomeLocationWaiting =>
      'En attente de la première position GPS. Un démarrage à froid à ciel ouvert peut prendre quelques minutes.';

  @override
  String get esphomeCoordinates => 'Dernières coordonnées';

  @override
  String get esphomeLocationDenied =>
      'Autorisation de localisation non accordée.';

  @override
  String get esphomeLocationAbsent => 'Aucun récepteur GPS.';

  @override
  String esphomeLocationError(String error) {
    return 'GPS indisponible : $error';
  }

  @override
  String get esphomeLocationUnsupported =>
      'Non disponible sur cet appareil : il n\'a pas de récepteur GPS.';

  @override
  String get settingNotificationsTransparencyTitle => 'Transparence';

  @override
  String get settingNotificationsTransparencyDescription =>
      'Laisse apparaître l\'écran derrière les cartes de notification. Le texte et les icônes restent opaques.';

  @override
  String get settingNotificationsBlurTitle => 'Flou d\'arrière-plan';

  @override
  String get settingNotificationsBlurDescription =>
      'Floute ce qui apparaît à travers une carte de notification transparente. Remarque : le flou ne peut pas être appliqué par-dessus la surface du tableau de bord Home Assistant.';

  @override
  String get settingNotificationsChimeFileTitle => 'Son de notification';

  @override
  String get settingNotificationsChimeFileDescription =>
      'Les fichiers audio sont lus depuis Android/data/me.jxl.kiosk_satellite/files/sounds sur l\'appareil, également accessible depuis le gestionnaire de fichiers.';

  @override
  String get settingNotificationsVolumeTitle => 'Volume des notifications';

  @override
  String get settingNotificationsVolumeDescription =>
      'Le volume auquel le son de notification est joué, indépendamment des volumes multimédia et assistant.';

  @override
  String get esphomeNotifications => 'Notifications';

  @override
  String get esphomeNotificationsHelp =>
      'Transparence, flou, son de notification, notification de test';

  @override
  String get esphomeAppearance => 'Apparence';

  @override
  String get esphomeSound => 'Son';

  @override
  String get esphomeNotificationTest => 'Notification de test';

  @override
  String esphomeNotificationHelp(String action) {
    return 'Les notifications sont envoyées depuis Home Assistant avec l\'action $action. Le test en affiche une par-dessus le tableau de bord.';
  }

  @override
  String get esphomeNotificationBody =>
      'Voici l\'aspect et le son d\'une notification de Home Assistant.';

  @override
  String get esphomeNotificationSearch =>
      'L\'action Home Assistant qui envoie les notifications, et un bouton pour en afficher une.';

  @override
  String get esphomeLocation => 'Localisation';

  @override
  String get esphomeLocationSearch =>
      'L\'autorisation de localisation dont les capteurs de localisation ont besoin.';

  @override
  String get esphomeBluetoothSearch =>
      'L\'autorisation Appareils à proximité dont le proxy Bluetooth a besoin pour rechercher.';

  @override
  String get esphomeLocationMissing =>
      'Sans cela, le récepteur GPS ne peut pas être lu et les capteurs de localisation restent inconnus.';

  @override
  String get esphomeLocationServicesOff =>
      'La localisation est désactivée dans les paramètres de l\'appareil, le récepteur ne fournit donc rien.';

  @override
  String get esphomeLocationApproximate =>
      'Seule la localisation approximative est autorisée, alors que le récepteur GPS a besoin de la localisation précise.';

  @override
  String get esphomeLocationGranted =>
      'Les capteurs de localisation peuvent lire le récepteur GPS.';

  @override
  String get esphomeBluetoothGranted =>
      'Le proxy peut rechercher les appareils Bluetooth à proximité.';

  @override
  String get esphomeBluetoothMissing =>
      'Sans cela, le proxy ne peut pas rechercher d\'appareils.';

  @override
  String get esphomeBluetoothLocationMissing =>
      'Android ne transmet les résultats de recherche Bluetooth, balises comprises, que si la localisation est accordée. Le proxy ne lit jamais la position de l\'appareil.';

  @override
  String get esphomeBluetoothLocationOff =>
      'La localisation est désactivée dans les paramètres de l\'appareil, la recherche Bluetooth ne trouve donc rien.';

  @override
  String get esphomeBluetoothBeacons =>
      'La recherche Bluetooth peut détecter les balises.';

  @override
  String get esphomeSent => 'Envoyé';

  @override
  String get esphomeNotsaved => 'Non enregistré';

  @override
  String get settingEsphomeEnabledTitle => 'Activer ESPHome';

  @override
  String get settingEsphomeEnabledDescription =>
      'Présenter ce kiosque à Home Assistant comme un appareil ESPHome : ses capteurs et contrôles en tant qu\'entités natives. Détecté automatiquement.';

  @override
  String get settingEsphomeEntitiesTitle => 'Exposer les entités du kiosque';

  @override
  String get settingEsphomeEntitiesDescription =>
      'Fournir les capteurs et contrôles de cet appareil comme entités ESPHome.';

  @override
  String get settingEsphomeExcludedEntitiesTitle => 'Entités exclues';

  @override
  String get settingEsphomeExcludedEntitiesDescription =>
      'Choisissez les entités à exclure de Home Assistant. Toutes les autres entités disponibles sont exposées. L\'enregistrement reconnecte ESPHome.';

  @override
  String get settingEsphomeNodeNameTitle => 'Nom du nœud';

  @override
  String get settingEsphomeNodeNameDescription =>
      'Identifie ce kiosque sur le réseau. Home Assistant s\'en sert pour former les noms de ses actions ; le renommer renomme donc ces actions.';

  @override
  String get settingEsphomeNodeNamePlaceholder => 'Défini au premier démarrage';

  @override
  String get settingBtproxyKeyTitle => 'Clé de chiffrement';

  @override
  String get settingBtproxyKeyDescription =>
      'Collez cette clé dans Home Assistant lorsqu\'il demande la clé de chiffrement. Générée automatiquement au premier démarrage.';

  @override
  String get settingBtproxyKeyPlaceholder => 'Générée au premier démarrage';

  @override
  String get settingBtproxyPortTitle => 'Port API';

  @override
  String get settingBtproxyPortDescription =>
      'Le port auquel Home Assistant se connecte. Laissez vide pour le port standard ESPHome, 6053.';

  @override
  String esphomeStartFailed(String error) {
    return 'Le démarrage du serveur ESPHome a échoué : $error';
  }

  @override
  String get esphomeExcludedInvalid =>
      'Choisissez une liste d\'identifiants d\'entités.';

  @override
  String settingsMadeBy(String heart, String author) {
    return 'Fait avec $heart par $author';
  }

  @override
  String get settingsBuyCoffee => 'M\'offrir un café';

  @override
  String get settingClapStrictnessTitle => 'Détection des claquements';

  @override
  String get settingClapDetectionDescription =>
      'Le mode Strict exige des claquements plus forts et régulièrement espacés. Grande pièce laisse aux claquements le temps de s\'estomper dans une pièce qui résonne.';

  @override
  String get gestureStrictnessStandard => 'Standard';

  @override
  String get gestureStrictnessStrict => 'Strict';

  @override
  String get gestureStrictnessLargeRoom => 'Grande pièce';

  @override
  String get gestureOff => 'Les gestes sont désactivés';

  @override
  String get gestureOffHelp =>
      'L\'option « Désactiver les gestes » est activée dans les paramètres du Mode kiosque.';

  @override
  String get gestureEmpty => 'Aucun geste configuré';

  @override
  String get gestureEmptyHelp =>
      'Un geste déclenche son action sans aucun contrôle visible.';

  @override
  String get gestureDeleteTooltip => 'Supprimer le geste';

  @override
  String get gestureDeleteTitle => 'Supprimer le geste ?';

  @override
  String gestureDeleteMessage(String trigger, String action) {
    return 'Retirer ce geste ? Déclencheur : $trigger. Action : $action.';
  }

  @override
  String get gestureAdd => 'Ajouter un geste';

  @override
  String get gestureAddHelp =>
      'Choisissez un geste et l\'action qu\'il déclenche.';

  @override
  String get gestureTouchHelp =>
      'Les gestes sont observés, pas bloqués : les appuis atteignent aussi le tableau de bord. Les coins et les gestes à plusieurs doigts évitent donc d\'y déclencher quoi que ce soit.';

  @override
  String get gestureClapper => 'Détecteur de claquements';

  @override
  String get gestureReadFailed => 'Impossible de lire les paramètres.';

  @override
  String get gestureHandGestures => 'Gestes de la main';

  @override
  String get settingHandGestureHoldSecondsTitle => 'Durée de maintien';

  @override
  String get settingHandGestureHoldSecondsDescription =>
      'Maintenez le même geste des doigts pendant cette durée avant de lancer son action. Augmentez-la pour réduire les déclenchements accidentels.';

  @override
  String get gestureHoldInstant => 'Immédiat';

  @override
  String gestureHoldSeconds(String seconds) {
    return '$seconds s';
  }

  @override
  String get gestureGroundControlVisionMatch => 'Ground Control Vision Match';

  @override
  String get settingGesturesFaceWhoTitle => 'Gestes des doigts pour';

  @override
  String get settingGesturesFaceWhoDescription =>
      'Avec Personnes choisies, les gestes Montrer des doigts ne s\'exécutent que lorsqu\'une des personnes choisies ci-dessous est reconnue au kiosque.';

  @override
  String get gesturesFaceWhoOptionAnyone => 'Tout le monde';

  @override
  String get gesturesFaceWhoOptionPeople => 'Personnes choisies';

  @override
  String get settingGesturesFacePeopleTitle => 'Personnes';

  @override
  String get settingGesturesFacePeopleDescription =>
      'Choisissez qui peut utiliser les gestes des doigts. Si personne n\'est choisi, toute personne reconnue le peut.';

  @override
  String get settingGroundControlEnabledTitle => 'Activer Ground Control';

  @override
  String get settingGroundControlEnabledDescriptionVisionMatch =>
      'Se connecter à Kiosk Satellite Ground Control, qui exécute Voice Match et Vision Match sur une machine puissante.';

  @override
  String get settingGroundControlAddressTitle => 'Adresse';

  @override
  String get settingGroundControlAddressDescription =>
      'Laissez vide pour trouver Ground Control sur le réseau. Saisissez-en une pour Ground Control sur un autre réseau.';

  @override
  String get groundControlLooking =>
      'Recherche de Ground Control sur le réseau.';

  @override
  String get groundControlWaitingApproval => 'En attente d\'approbation';

  @override
  String get groundControlApproveHint =>
      'Approuvez ce kiosque sur la page Kiosks de l\'app Ground Control.';

  @override
  String get groundControlDeclined => 'Refusé';

  @override
  String get groundControlDeclinedHint =>
      'Ce kiosque a été refusé dans l\'app Ground Control. Approuvez-le sur la page Kiosks.';

  @override
  String get groundControlNotAccepted => 'Non accepté';

  @override
  String get groundControlUnsignedBuild =>
      'Cette version de Kiosk Satellite ne peut pas se connecter à Ground Control.';

  @override
  String get groundControlApp => 'App Ground Control';

  @override
  String get groundControlArchitecture => 'Architecture';

  @override
  String get groundControlRunsOn => 'S\'exécute sur';

  @override
  String get groundControlFeatures => 'Fonctionnalités';

  @override
  String get settingGroundControlVoiceMatchTitle => 'Voice Match';

  @override
  String get settingVisionMatchEnabledTitle => 'Vision Match';

  @override
  String get settingVisionMatchEnableTitle => 'Activer Vision Match';

  @override
  String get settingVisionMatchFaceDetectionTitle =>
      'Activer la détection de visage';

  @override
  String get settingVisionMatchHandGesturesTitle =>
      'Activer les gestes de la main';

  @override
  String get visionMatchFeaturesHint =>
      'Reconnaissance et détection de visage, gestes de la main et détection de présence';

  @override
  String get settingVisionMatchEnabledDescriptionGroundControl =>
      'Détection de visage, gestes de la main et reconnaissance faciale. Nécessite Ground Control.';

  @override
  String get settingVisionMatchFaceDetectionDescriptionGroundControl =>
      'Exécuter la détection de visage sur Ground Control. Désactiver pour l\'exécuter sur l\'appareil.';

  @override
  String get settingVisionMatchHandGesturesDescriptionGroundControl =>
      'Exécuter la détection des gestes de la paume et des doigts sur Ground Control. Désactiver pour l\'exécuter sur l\'appareil.';

  @override
  String get settingVisionMatchFaceRecognitionTitle =>
      'Activer la reconnaissance faciale';

  @override
  String get settingVisionMatchFaceRecognitionDescriptionGroundControl =>
      'Reconnaît qui regarde le kiosque et l\'affiche dans le capteur Face. Nécessite la détection de visage sur Ground Control.';

  @override
  String get groundControlFaceRecognition => 'Reconnaissance faciale';

  @override
  String get faceEnrollRowTitle => 'Enregistrer un visage';

  @override
  String get faceEnrollRowDescription =>
      'Choisissez une personne, puis suivez les étapes à l\'écran. Cela prend environ une demi-minute.';

  @override
  String get faceEnrollPickTitle => 'Le visage de qui ?';

  @override
  String get faceEnrollNewPerson => 'Nouvelle personne';

  @override
  String get faceEnrollEnrolled => 'Visage enregistré';

  @override
  String get faceEnrollNameLabel => 'Nom';

  @override
  String get faceEnrollStart => 'Commencer';

  @override
  String get settingVisionMatchFaceConfirmsVoiceTitle =>
      'Confirmer les voix par les visages';

  @override
  String get settingVisionMatchFaceConfirmsVoiceDescription =>
      'Accepter une voix proche quand le visage de la même personne est reconnu devant le kiosque. Seule la personne à l\'empreinte vocale la plus proche peut être reconnue ainsi.';

  @override
  String get groundControlUsedElsewhere => 'Utilisé dans d\'autres paramètres';

  @override
  String get settingVisionMatchLinkFaceWhoDescription =>
      'Économiseur d\'écran > Détection de visage > Ground Control Vision Match';

  @override
  String get groundControlValueOn => 'Activé';

  @override
  String get groundControlValueOff => 'Désactivé';

  @override
  String groundControlValuePeople(String option, String names) {
    return '$option : $names';
  }

  @override
  String get groundControlTagHint =>
      'Un paramètre Ground Control. En savoir plus';

  @override
  String get groundControlTagTitle => 'Un paramètre Ground Control';

  @override
  String get groundControlTagVision =>
      'Ce paramètre nécessite Kiosk Satellite Ground Control. Ground Control est une application distincte qui tourne sur un ordinateur de votre maison. Le paramètre utilise la reconnaissance faciale et ne s\'affiche que lorsque la reconnaissance faciale est activée dans Paramètres > Ground Control > Vision Match.';

  @override
  String get groundControlTagVoice =>
      'Ce paramètre nécessite Kiosk Satellite Ground Control. Ground Control est une application distincte qui tourne sur un ordinateur de votre maison. Le paramètre utilise Voice Match et ne s\'affiche que lorsque Voice Match est activé dans Paramètres > Ground Control > Voice Match.';

  @override
  String get settingVisionMatchLinkKioskPinDescription =>
      'Mode kiosque > Ground Control Vision Match';

  @override
  String get settingVisionMatchLinkLockdownDescription =>
      'Mode verrouillage > Ground Control Vision Match';

  @override
  String get groundControlRecognitionCards => 'Cartes de reconnaissance';

  @override
  String get settingVisionMatchShowArrivalsTitle => 'Afficher les arrivées';

  @override
  String get settingVisionMatchShowArrivalsDescription =>
      'Affiche une carte avec la photo et le nom de la personne quand quelqu\'un est reconnu devant le kiosque. Elle réapparaît pour la même personne après une absence d\'une minute.';

  @override
  String get settingVisionMatchShowActionsTitle =>
      'Afficher les actions par visage';

  @override
  String get settingVisionMatchShowActionsGeneralDescription =>
      'Affiche une petite carte chaque fois que quelque chose change sur le kiosque parce qu\'un visage a été reconnu.';

  @override
  String get settingVisionMatchCardPositionTitle => 'Position des cartes';

  @override
  String get settingVisionMatchCardPositionDescription =>
      'Le coin de l\'écran où les deux cartes s\'affichent. Pendant l\'aperçu caméra, elles s\'affichent à côté.';

  @override
  String get recognitionCardPinSkipped => 'Code PIN ignoré';

  @override
  String get recognitionCardLockdownOff => 'Mode verrouillage désactivé';

  @override
  String get recognitionCardVoiceConfirmed => 'Voix confirmée';

  @override
  String get recognitionCardCalendarFocused => 'Calendrier mis en avant';

  @override
  String get recognitionCardGlanceActionAllowed => 'Action d\'appui autorisée';

  @override
  String get settingVisionMatchPresenceSensorsTitle => 'Capteurs de présence';

  @override
  String get settingVisionMatchPresenceSensorsDescription =>
      'Ajoute les capteurs Presence et Looking at the kiosk à Home Assistant. La caméra reste allumée et les visages sont recherchés à chaque mouvement, même écran éteint.';

  @override
  String get settingVisionMatchLinkGestureWhoDescription =>
      'Gestes > Ground Control Vision Match';

  @override
  String get settingVisionMatchLinkGlanceWhoDescription =>
      'Économiseur d\'écran > En un coup d\'œil > Ground Control Vision Match';

  @override
  String get settingVisionMatchLinkCalendarFocusDescription =>
      'Calendrier > Ground Control Vision Match';

  @override
  String get haCustomPages => 'Pages personnalisées';

  @override
  String get haCustomPagesHintDashboard =>
      'Vos pages HTML personnalisées affichées comme tableau de bord';

  @override
  String get settingHaCustomPagesSocketTitle =>
      'Partager la connexion Home Assistant';

  @override
  String get settingHaCustomPagesSocketDescription =>
      'Les pages personnalisées communiquent avec Home Assistant via la connexion du kiosque, sans jeton dans la page.';

  @override
  String get haCustomPagesAdd => 'Ajouter une page';

  @override
  String get haCustomPagesEmptyAnyServer =>
      'Ajoutez des pages HTML du dossier www de Home Assistant ou d\'un autre serveur pour les choisir comme un tableau de bord.';

  @override
  String get haCustomPagesGuide => 'Guide des pages personnalisées';

  @override
  String get haCustomPagesGuideHint =>
      'Comment créer une page qui communique avec Home Assistant.';

  @override
  String get haCustomPageAddTitle => 'Ajouter une page personnalisée';

  @override
  String get haCustomPageEditTitle => 'Modifier la page personnalisée';

  @override
  String get haCustomPageName => 'Nom';

  @override
  String get haCustomPageLocation => 'Chemin ou URL';

  @override
  String get haCustomPageLocationHint =>
      'Un fichier du dossier www de Home Assistant, par exemple /local/dashboard.html, ou l\'URL d\'une page sur un autre serveur.';

  @override
  String get haCustomPageNameMissing => 'Saisissez un nom.';

  @override
  String get haCustomPageLocationInvalid =>
      'Saisissez un chemin sous /local/ ou une URL http ou https.';

  @override
  String get haCustomPageDuplicate => 'Une autre page utilise déjà ce chemin.';

  @override
  String get haCustomPageNotFound =>
      'Home Assistant n\'a aucun fichier à ce chemin.';

  @override
  String get haCustomPageUrlNotFound =>
      'Le serveur n\'a aucune page à cette URL.';

  @override
  String get haCustomPageUnreachable => 'Impossible de joindre Home Assistant.';

  @override
  String get haCustomPageUrlUnreachable => 'Impossible de joindre le serveur.';

  @override
  String haCustomPageStatus(String code) {
    return 'Home Assistant a répondu avec le code HTTP $code.';
  }

  @override
  String haCustomPageUrlStatus(String code) {
    return 'Le serveur a répondu avec le code HTTP $code.';
  }

  @override
  String get settingHaHoldModeTitle => 'Mode maintien';

  @override
  String get settingHaHoldModeDescription =>
      'Garder la vue actuelle à l\'écran : l\'économiseur d\'écran, la rotation des vues du tableau de bord et la minuterie de retour à l\'accueil sont suspendus jusqu\'à sa désactivation.';

  @override
  String get settingHaHoldReleaseMinutesTitle =>
      'Terminer le maintien automatiquement après';

  @override
  String get settingHaHoldReleaseMinutesDescription =>
      'Désactive automatiquement le mode maintien après la durée définie. Réglez sur 0 pour maintenir jusqu\'à une désactivation manuelle.';

  @override
  String get haHoldHint =>
      'Épingler la vue actuelle, fin automatique, entrée de menu';

  @override
  String get haNever => 'Jamais';

  @override
  String haMinutes(String minutes) {
    return '$minutes min';
  }

  @override
  String haHours(String hours) {
    return '$hours h';
  }

  @override
  String haHoursMinutes(String hours, String minutes) {
    return '$hours h $minutes min';
  }

  @override
  String get settingDisableSuspendTitle => 'Rester connecté en arrière-plan';

  @override
  String get settingDisableSuspendDescription =>
      'Désactive le paramètre « Suspendre les connexions en arrière-plan » de Home Assistant, qui couperait sinon la connexion quelques minutes après l\'extinction de l\'écran.';

  @override
  String get settingFreezeOnScreensaverTitle =>
      'Suspendre le tableau de bord pendant l\'économiseur d\'écran';

  @override
  String get settingFreezeOnScreensaverDescription =>
      'Arrête de dessiner le tableau de bord tant que l\'économiseur d\'écran le recouvre, ce qui réduit l\'usage du CPU et du GPU ; la connexion reste active. Ne s\'applique pas à l\'économiseur d\'écran Tamisé.';

  @override
  String get settingWsFilterTitle =>
      'Filtrer les mises à jour du tableau de bord';

  @override
  String get settingWsFilterDescription =>
      'Ne traiter que les mises à jour des entités présentes sur la vue actuelle, réduisant les saccades sur les tablettes peu puissantes. Les vues qui ne peuvent pas être analysées restent non filtrées.';

  @override
  String get settingPauseDashboardCamerasTitle =>
      'Suspendre les flux caméra du tableau de bord HA pendant l\'économiseur d\'écran';

  @override
  String get settingPauseDashboardCamerasDescription =>
      'Suspend les flux caméra pris en charge dont le son est coupé, sur le tableau de bord Home Assistant, tant que l\'économiseur d\'écran le recouvre. Les flux se reconnectent à sa fermeture. N\'affecte pas la caméra de l\'appareil ni la fonctionnalité Flux de caméras.';

  @override
  String get haOptimizations => 'Optimisations';

  @override
  String get haOptimizationsHint =>
      'Connexion en arrière-plan, pause du tableau de bord et des caméras, filtre de mise à jour';

  @override
  String get haScanUnavailable =>
      'Les détails d\'analyse ne sont pas disponibles pour la vue actuelle.';

  @override
  String get haScanDetails => 'Détails de l\'analyse du tableau de bord';

  @override
  String haWatchedTitle(String count) {
    return 'Entités surveillées ($count)';
  }

  @override
  String get haWatched => 'Entités surveillées';

  @override
  String get haEntityListUnavailable =>
      'La liste des entités n\'est pas disponible pour le moment.';

  @override
  String haWatching(String count) {
    return '$count entités surveillées sur cette vue.';
  }

  @override
  String get haNoUpdates =>
      'Aucune mise à jour au cours de la dernière minute.';

  @override
  String haFiltered(String percent, String dropped, String total) {
    return '$percent % des mises à jour filtrées au cours de la dernière minute ($dropped sur $total).';
  }

  @override
  String get haRawUpdates =>
      'Un élément de cette page reçoit de toute façon chaque mise à jour d\'entité : le filtrage apporte donc moins de gain ici.';

  @override
  String get haAllStates =>
      'Cette vue lit tous les états d\'entités : ses mises à jour ne sont donc pas filtrées.';

  @override
  String get haUnknownEntities =>
      'Les entités de cette vue ne peuvent pas être déterminées : ses mises à jour ne sont donc pas filtrées.';

  @override
  String get haWaiting => 'En attente du chargement du tableau de bord…';

  @override
  String get haShowScan => 'Afficher les détails de l\'analyse.';

  @override
  String haThreshold(String count) {
    return 'Cette vue utilise $count entités, ce qui dépasse le seuil de filtrage. Le filtrage est désactivé.';
  }

  @override
  String get haCustomPageFilter => 'Non utilisé sur les pages personnalisées.';

  @override
  String get settingHaReturnHomeEnabledTitle =>
      'Revenir à la vue d\'accueil du tableau de bord';

  @override
  String get settingHaReturnHomeEnabledDescription =>
      'Revenir au tableau de bord configuré ci-dessus après une période d\'inactivité.';

  @override
  String get settingHaReturnHomeSecondsTitle => 'Revenir après (secondes)';

  @override
  String get settingHaReturnHomeSecondsDescription =>
      'Période d\'inactivité avant que le kiosque revienne à l\'accueil.';

  @override
  String get haReturnHint => 'Revenir à la vue d\'accueil en cas d\'inactivité';

  @override
  String get haReturnDisabled =>
      'Désactivé tant que la rotation des vues du tableau de bord est activée.';

  @override
  String get haReturnNoPath =>
      'Le tableau de bord configuré n\'a pas de chemin de vue vers lequel revenir.';

  @override
  String haReturnPath(String path) {
    return 'Revient à « $path » après le délai.';
  }

  @override
  String get haReturnCompass =>
      'Avec la navigation Compass, chaque vue de tableau de bord de la disposition revient à la vue choisie pour elle après le délai.';

  @override
  String get settingHaRotationEnabledTitle =>
      'Activer la rotation des vues du tableau de bord';

  @override
  String get settingHaRotationEnabledDescription =>
      'Parcourir les vues sélectionnées du tableau de bord en boucle infinie, en affichant chacune pendant le nombre de secondes choisi.';

  @override
  String get settingHaRotationSecondsTitle => 'Secondes par vue';

  @override
  String get settingHaRotationSecondsDescription =>
      'Durée d\'affichage de chaque vue à l\'écran.';

  @override
  String get settingHaRotationPauseSecondsTitle =>
      'Suspendre la rotation lors d\'une interaction (secondes)';

  @override
  String get settingHaRotationPauseSecondsDescription =>
      'Un appui sur l\'écran suspend la rotation pendant cette durée ; chaque nouvel appui relance le décompte. Les interactions vocales suspendent la rotation jusqu\'à leur fin. 0 laisse la rotation continuer malgré les appuis.';

  @override
  String get settingHaRotationCrossfadeTitle => 'Fondu entre les vues';

  @override
  String get settingHaRotationCrossfadeDescription =>
      'Fondu vers l\'arrière-plan puis vers la vue suivante au lieu d\'un changement instantané. Passer à un autre tableau de bord ou à une page externe reste instantané.';

  @override
  String get settingHaRotationFadeSecondsTitle => 'Durée du fondu (secondes)';

  @override
  String get settingHaRotationFadeSecondsDescription =>
      'Durée combinée du fondu sortant et entrant. Le chargement de la vue suivante peut ajouter du temps, surtout lors de sa première visite.';

  @override
  String get haRotation => 'Rotation des vues du tableau de bord';

  @override
  String get haRotationHint => 'Parcours des vues, temps d\'affichage, fondu';

  @override
  String get haExternalPages => 'Pages externes';

  @override
  String get haFadeError =>
      'Choisissez une durée de fondu entre 0,2 et 5 secondes.';

  @override
  String get haPauseRemoteHelp =>
      'Un appui suspend la rotation pendant cette durée ; chaque nouvel appui relance le décompte. Les interactions vocales suspendent toujours la rotation jusqu\'à leur fin. 0 laisse la rotation continuer.';

  @override
  String get settingHaUrlTitle => 'URL de base de Home Assistant';

  @override
  String get settingHaUrlDescription =>
      'ex. https://homeassistant.local:8123, sans chemin de tableau de bord.';

  @override
  String get settingHaTokenTitle => 'Jeton d\'accès de longue durée';

  @override
  String get settingHaTokenDescription =>
      'Créé dans votre profil HA → Sécurité.';

  @override
  String get settingHaAutoLoginTitle => 'Se connecter automatiquement';

  @override
  String get settingHaAutoLoginDescription =>
      'Se connecte au tableau de bord avec le jeton d\'accès ci-dessus au lieu d\'afficher la page de connexion Home Assistant.';

  @override
  String get haValidate => 'Valider';

  @override
  String get haValidateConnection => 'Valider la connexion';

  @override
  String get haChecking => 'Vérification…';

  @override
  String get haConnected => 'Connecté';

  @override
  String get haConnectedRemote => 'Connecté.';

  @override
  String get haNotValidated =>
      'Pas encore validée. Les paramètres ci-dessous se débloquent une fois la connexion vérifiée.';

  @override
  String get haConnectFailed => 'Connexion impossible.';

  @override
  String get haNotConfigured => 'URL et jeton Home Assistant non configurés';

  @override
  String get haInvalidToken => 'jeton invalide';

  @override
  String haUnreachable(String error) {
    return 'Impossible de joindre Home Assistant : $error';
  }

  @override
  String get haProxy => 'Proxy de contexte sécurisé';

  @override
  String get haProxyHelp =>
      'Fait passer un Home Assistant en http simple par un proxy intégré à l\'application, pour que le navigateur active le microphone et les autres fonctionnalités réservées au https. Uniquement pour les URL http.';

  @override
  String get haProxyRemoteHelp =>
      'Fait passer un Home Assistant en http simple par un proxy intégré à l\'application, pour que le navigateur active le microphone et les autres fonctionnalités réservées au https. Disponible uniquement pour les URL http.';

  @override
  String get haProxyNotice =>
      'Cette URL Home Assistant utilise le http simple, et les navigateurs bloquent le microphone et d\'autres fonctionnalités sur les pages http. Kiosk Satellite va acheminer le tableau de bord via un proxy sécurisé intégré à l\'application pour que tout fonctionne. Il se peut que vous deviez vous reconnecter à Home Assistant.';

  @override
  String get haProxyRemoteNotice =>
      'Cette URL Home Assistant utilise le http simple, et les navigateurs bloquent le microphone et d\'autres fonctionnalités sur les pages http. Kiosk Satellite va acheminer le tableau de bord via un proxy sécurisé intégré à l\'application pour que tout fonctionne. Il se peut que vous deviez vous reconnecter à Home Assistant sur la tablette.';

  @override
  String get haDashboard => 'Tableau de bord';

  @override
  String get haChooseView => 'Choisir une vue';

  @override
  String get settingHaThemeTitle => 'Thème';

  @override
  String get settingHaThemeDescription =>
      'Clair ou sombre pour le tableau de bord Home Assistant, également réglable via l\'entité Thème dans Home Assistant. « Auto » suit les paramètres ci-dessous.';

  @override
  String get settingThemeMatchAppTitle =>
      'Synchroniser les thèmes Home Assistant avec Kiosk Satellite';

  @override
  String get settingThemeMatchAppDescription =>
      'Faire correspondre automatiquement votre thème Home Assistant à celui de l\'interface Kiosk Satellite.';

  @override
  String get settingThemeAutoTitle =>
      'Adapter le thème à l\'heure de la journée';

  @override
  String get settingThemeAutoDescription =>
      'Basculer Home Assistant entre clair et sombre selon un horaire. Conserve le thème sélectionné, en basculant uniquement sa variante claire/sombre.';

  @override
  String get settingThemeDarkAtTitle => 'Thème sombre à';

  @override
  String get settingThemeDarkAtDescription =>
      'Heure locale de passage au thème sombre.';

  @override
  String get settingThemeLightAtTitle => 'Thème clair à';

  @override
  String get settingThemeLightAtDescription =>
      'Heure locale de retour au thème clair.';

  @override
  String get settingThemeAutoAppTitle =>
      'Changer aussi le thème de l\'application';

  @override
  String get settingThemeAutoAppDescription =>
      'Basculer le thème propre de Kiosk Satellite (menu, paramètres) en même temps que le changement programmé de Home Assistant.';

  @override
  String get haThemeHint =>
      'Correspondre à l\'application, ou basculer entre clair et sombre selon un horaire';

  @override
  String get haThemeAuto => 'Auto';

  @override
  String get settingHaKioskModeTitle => 'Mode kiosque HA';

  @override
  String get settingHaKioskModeDescription =>
      'Masquer l\'en-tête et la barre latérale de Home Assistant. S\'applique immédiatement.';

  @override
  String get settingHaKioskHideHeaderTitle => 'Masquer l\'en-tête';

  @override
  String get settingHaKioskHideHeaderDescription =>
      'Masquer la barre d\'outils du tableau de bord et les onglets de vue tant que le mode kiosque HA est activé. Laissez désactivé si vous changez de vue depuis l\'en-tête.';

  @override
  String get settingHaKioskHideSidebarTitle => 'Masquer la barre latérale';

  @override
  String get settingHaKioskHideSidebarDescription =>
      'Masquer la barre de navigation latérale tant que le mode kiosque HA est activé.';

  @override
  String get settingHaDashboardCarouselTitle =>
      'Activer le carrousel de tableau de bord';

  @override
  String get settingHaDashboardCarouselDescription =>
      'Balayez vers la gauche ou la droite sur le tableau de bord pour passer d\'une vue à l\'autre. Les balayages sur les curseurs, cartes et éléments défilants ne sont pas concernés.';

  @override
  String get settingHaCarouselOverCardsTitle =>
      'Capturer les balayages sur les cartes';

  @override
  String get settingHaCarouselOverCardsDescription =>
      'Changer de vue même si le balayage commence sur une carte qui réagit aux balayages. Les curseurs continuent de fonctionner normalement.';

  @override
  String get settingHaHapticsTitle => 'Activer les vibrations';

  @override
  String get settingHaHapticsDescription =>
      'Vibrer lors de l\'utilisation des boutons, interrupteurs, cartes, curseurs et cadrans de thermostat. Nécessite un moteur de vibration.';

  @override
  String get settingHaHapticsStrengthTitle => 'Intensité des vibrations';

  @override
  String get settingHaHapticsStrengthDescription =>
      'Intensité de la vibration ressentie.';

  @override
  String get settingHaTapSoundTitle => 'Émettre un son à chaque appui';

  @override
  String get settingHaTapSoundDescription =>
      'Émettre le son d\'appui standard lors de l\'utilisation des boutons, interrupteurs, cartes, curseurs et cadrans de thermostat.';

  @override
  String get settingHaTapSoundVolumeTitle => 'Volume du son d\'appui';

  @override
  String get settingHaTapSoundVolumeDescription =>
      'Volume auquel le son d\'appui est joué.';

  @override
  String get haUserInterface => 'Interface utilisateur';

  @override
  String get haInterfaceHint =>
      'Mode kiosque, carrousel de tableau de bord, vibrations, sons d\'appui';

  @override
  String get haHaptics => 'Vibrations';

  @override
  String get haVibrationLight => 'Légère';

  @override
  String get haVibrationMedium => 'Moyenne';

  @override
  String get haVibrationStrong => 'Forte';

  @override
  String get settingHomeLauncherEnabledTitle => 'Agir comme écran d\'accueil';

  @override
  String get settingHomeLauncherEnabledDescription =>
      'Enregistrer Kiosk Satellite comme écran d\'accueil de l\'appareil : le kiosque se lance au démarrage de l\'appareil et chaque appui sur Accueil y ramène. Se désactive automatiquement et restaure le lanceur précédent si l\'application échoue à démarrer de manière répétée.';

  @override
  String get settingHomeKeepPinningTitle => 'Conserver l\'épinglage d\'écran';

  @override
  String get settingHomeKeepPinningDescription =>
      'Épingler l\'écran même lorsque Kiosk Satellite est l\'écran d\'accueil. Bloque nativement les boutons Applications récentes et Retour, mais rétablit la boîte de dialogue de confirmation d\'épinglage sur les appareils dont l\'application n\'est pas propriétaire (device owner).';

  @override
  String get kioskHomeScreen => 'Écran d\'accueil';

  @override
  String get kioskCheckingDevice => 'Vérification de l\'appareil...';

  @override
  String get kioskFireOs => 'Fire OS ne permet pas de remplacer son lanceur.';

  @override
  String get kioskUnsupported =>
      'Cet appareil ne permet pas de changer l\'écran d\'accueil.';

  @override
  String get kioskRecovered =>
      'Désactivé automatiquement après des échecs de démarrage répétés ; le lanceur précédent a été restauré. Réactivez l\'interrupteur pour réessayer.';

  @override
  String get kioskHeld =>
      'Kiosk Satellite est l\'écran d\'accueil. Le kiosque se lance au démarrage de l\'appareil et chaque appui sur Accueil y ramène.';

  @override
  String get kioskDisabled =>
      'Ce n\'est pas l\'écran d\'accueil. Activez Agir comme écran d\'accueil ci-dessus.';

  @override
  String get kioskWaiting =>
      'Pas encore l\'écran d\'accueil actuel : l\'appareil attend une confirmation.';

  @override
  String get kioskOpenHomeSettings => 'Ouvrir les paramètres d\'accueil';

  @override
  String get kioskSetDefault => 'Définir par défaut';

  @override
  String get kioskActive => 'Actif';

  @override
  String get kioskNotHome => 'Ce n\'est pas l\'écran d\'accueil.';

  @override
  String get kioskWaitingRemote =>
      'En attente d\'une confirmation sur l\'appareil : la boîte de dialogue système ou les paramètres d\'accueil s\'y ouvrent.';

  @override
  String get kioskSetDevice => 'Définir sur l\'appareil';

  @override
  String get settingIntercomAnswerModeTitle => 'Mode de réponse';

  @override
  String get settingIntercomAnswerModeDescription =>
      'Le mode « Sonner » vous demande d\'accepter l\'appel à l\'écran. Le mode « Répondre automatiquement » ouvre l\'appel après un carillon.';

  @override
  String get settingIntercomRingSecondsTitle => 'Sonner pendant';

  @override
  String get settingIntercomRingSecondsDescription =>
      'Durée de sonnerie d\'un appel avant qu\'il ne soit considéré comme manqué.';

  @override
  String get settingIntercomRingSoundTitle => 'Sonnerie';

  @override
  String get settingIntercomRingSoundVolumeDescription =>
      'Jouée au volume de la sonnerie.';

  @override
  String get settingIntercomRingVolumeTitle => 'Volume de la sonnerie';

  @override
  String get settingIntercomRingVolumeDescription =>
      'Volume de la sonnerie des appels, indépendamment du volume multimédia.';

  @override
  String get settingIntercomAcceptAnnouncementsTitle => 'Accepter les annonces';

  @override
  String get settingIntercomAcceptAnnouncementsDescription =>
      'Lire les annonces « Annoncer à tous » envoyées par les autres kiosques.';

  @override
  String get intercomOptionAnswerRing => 'Sonner';

  @override
  String get intercomOptionAnswerAuto => 'Répondre automatiquement';

  @override
  String get intercomOptionAnswerDnd => 'Ne pas déranger';

  @override
  String get intercomOptionAnswer15 => '15 secondes';

  @override
  String get intercomOptionAnswer30 => '30 secondes';

  @override
  String get intercomOptionAnswer45 => '45 secondes';

  @override
  String get intercomOptionAnswer60 => '60 secondes';

  @override
  String get intercomAnswerSection => 'Réponse';

  @override
  String get settingIntercomEnabledTitle => 'Activer l\'interphone';

  @override
  String get settingIntercomEnabledDescription =>
      'Appeler les autres kiosques sur ce réseau et recevoir leurs appels.';

  @override
  String get settingIntercomKeyTitle => 'Clé de l\'interphone';

  @override
  String get settingIntercomKeyDescription =>
      'Les kiosques ayant la même clé peuvent s\'appeler entre eux. La Gestion de flotte peut la synchroniser.';

  @override
  String get settingIntercomKeyPlaceholder =>
      'Créée lors de l\'activation de l\'interphone';

  @override
  String get intercomNeedsAdmin =>
      'L\'interphone nécessite l\'administration à distance';

  @override
  String get intercomAdminHelp =>
      'Les kiosques se trouvent et se joignent entre eux grâce à elle. Activez Gestion à distance et Trouver d\'autres kiosques dans Appareil, puis revenez ici.';

  @override
  String get intercomChangeKey => 'Changer la clé';

  @override
  String get intercomChangeKeyHelp =>
      'Collez la clé d\'un autre kiosque, ou créez-en une nouvelle.';

  @override
  String get intercomChange => 'Changer';

  @override
  String get intercomKeyWarning =>
      'Les kiosques ayant cette clé peuvent s\'appeler entre eux. Une nouvelle clé coupe ce kiosque des autres jusqu\'à ce qu\'ils l\'obtiennent aussi.';

  @override
  String get intercomRegenerate => 'Régénérer';

  @override
  String get intercomKeyChanged => 'Clé modifiée';

  @override
  String get intercomNotSet => 'Non définie';

  @override
  String get intercomOpen => 'Ouvrir';

  @override
  String get settingIntercomTlsTitle => 'Chiffrer les communications';

  @override
  String get settingIntercomTlsDescription =>
      'Utilise TLS pour chiffrer les appels intercom entre kiosques. Cette option doit être activée sur tous les kiosques participant à l’appel.';

  @override
  String get intercomKiosks => 'Kiosques';

  @override
  String get intercomRosterHelp =>
      'Kiosques détectés et membres enregistrés de la flotte. Un kiosque est prêt lorsqu’il est joignable, que l’intercom est activé et qu’il utilise la même clé et les mêmes paramètres de chiffrement.';

  @override
  String get intercomNoOther => 'Aucun autre kiosque trouvé';

  @override
  String get intercomRosterDeviceHelp =>
      'Les kiosques avec Gestion à distance et Trouver d\'autres kiosques activés apparaissent ici.';

  @override
  String get intercomNoneHeard => 'Aucun kiosque trouvé';

  @override
  String get intercomRosterRemoteHelp =>
      'Les kiosques apparaissent via la découverte réseau ou l\'appartenance enregistrée à une flotte. Gestion à distance et Trouver d\'autres kiosques doivent être activés.';

  @override
  String get intercomReady => 'Prêt';

  @override
  String get intercomOff => 'Interphone désactivé';

  @override
  String get intercomDifferentKey => 'Clé différente';

  @override
  String get intercomUnreachable => 'Injoignable';

  @override
  String get intercomOffline => 'Hors ligne';

  @override
  String get intercomChecking => 'Vérification…';

  @override
  String get settingIntercomTalkModeTitle => 'Mode de conversation';

  @override
  String get settingIntercomTalkModeDescription =>
      'Avec « Appuyer pour parler », la voix est transmise tant que le bouton est maintenu. Avec « Mains libres », le microphone reste ouvert pendant tout l\'appel.';

  @override
  String get intercomOptionTalkPtt => 'Appuyer pour parler';

  @override
  String get intercomOptionTalkHandsfree => 'Mains libres';

  @override
  String get settingIntercomMaxCallMinutesTitle => 'Durée maximale d\'appel';

  @override
  String get settingIntercomMaxCallMinutesDescription =>
      'Les appels se terminent d\'eux-mêmes après cette durée.';

  @override
  String get intercomOptionCallUnlimited => 'Illimitée';

  @override
  String get intercomOptionCall1 => '1 minute';

  @override
  String get intercomOptionCall2 => '2 minutes';

  @override
  String get intercomOptionCall5 => '5 minutes';

  @override
  String get intercomOptionCall10 => '10 minutes';

  @override
  String get intercomOptionCall15 => '15 minutes';

  @override
  String get intercomOptionCall20 => '20 minutes';

  @override
  String get intercomOptionCall30 => '30 minutes';

  @override
  String get intercomOptionCall45 => '45 minutes';

  @override
  String get intercomOptionCall60 => '60 minutes';

  @override
  String get settingIntercomHangupKeyTitle =>
      'Raccrocher en appuyant sur ce bouton';

  @override
  String get settingIntercomHangupKeyDescription =>
      'Pendant un appel, le bouton y met fin au lieu de remplir sa fonction habituelle.';

  @override
  String get intercomOptionHangupOff => 'Désactivé';

  @override
  String get intercomOptionHangupVolumeUp => 'Volume +';

  @override
  String get intercomOptionHangupVolumeDown => 'Volume -';

  @override
  String get intercomOptionHangupMute => 'Couper le son';

  @override
  String get intercomOptionHangupHelp => 'Aide';

  @override
  String get settingIntercomHangupKeyRingingTitle =>
      'Bouton de raccrochage pendant la sonnerie';

  @override
  String get settingIntercomHangupKeyRingingDescription =>
      'Ce que fait le bouton quand un appel sonne ici.';

  @override
  String get intercomOptionHangupRingingAnswer => 'Accepter';

  @override
  String get intercomOptionHangupRingingDecline => 'Refuser';

  @override
  String get intercomOptionHangupRingingIgnore => 'Ignorer';

  @override
  String get settingIntercomCallButtonsTitle => 'Boutons d\'appel';

  @override
  String get settingIntercomCallButtonsDescription =>
      'Boutons sur l\'écran du kiosque appelé. Un appui exécute l\'action sur ce kiosque.';

  @override
  String get intercomCallButtonsAdd => 'Ajouter un bouton';

  @override
  String get intercomCallButtonIcon => 'Icône';

  @override
  String get intercomTalkSection => 'Conversation';

  @override
  String get settingIntercomVideoTitle => 'Appels vidéo';

  @override
  String get settingIntercomVideoDescription =>
      'Envoie et affiche la vidéo pendant les appels.';

  @override
  String get settingIntercomVideoQualityTitle => 'Qualité vidéo';

  @override
  String get settingIntercomVideoQualityDescription =>
      'Une qualité supérieure utilise plus de CPU.';

  @override
  String get intercomOptionVideoLow => 'Basse';

  @override
  String get intercomOptionVideoMedium => 'Moyenne';

  @override
  String get intercomOptionVideoHigh => 'Haute';

  @override
  String get intercomVideoSection => 'Vidéo';

  @override
  String get settingIntercomAutoAnswerCameraTitle =>
      'Répondre avec la caméra activée';

  @override
  String get settingIntercomAutoAnswerCameraDescription =>
      'Les appels vidéo pris automatiquement s\'ouvrent avec la caméra activée.';

  @override
  String get settingKioskAllowDrawerTitle =>
      'Autoriser le menu avec actions rapides';

  @override
  String get settingKioskAllowQuickControlsDescription =>
      'Affiche le menu sans le geste de sortie ni le code PIN, limité aux actions sélectionnées ci-dessous. En navigation Classique, un balayage depuis le bord l\'ouvre. Dans Compass, c\'est la vue Commandes rapides.';

  @override
  String get settingKioskAllowDashboardTitle => 'Tableau de bord';

  @override
  String get settingKioskAllowDashboardDescription =>
      'Recharger la page de démarrage.';

  @override
  String get settingKioskAllowHaKioskTitle => 'Mode kiosque HA';

  @override
  String get settingKioskAllowHaKioskDescription =>
      'Afficher ou masquer l\'en-tête et la barre latérale de Home Assistant.';

  @override
  String get settingKioskAllowCameraTitle => 'Vue caméra';

  @override
  String get settingKioskAllowCameraDescription =>
      'Ouvrir la vue caméra par défaut.';

  @override
  String get settingKioskAllowIntercomTitle => 'Interphone';

  @override
  String get settingKioskAllowIntercomDescription =>
      'Appeler d\'autres kiosques depuis le menu du kiosque.';

  @override
  String get settingKioskAllowMusicTitle => 'Music Assistant';

  @override
  String get settingKioskAllowMusicDescription =>
      'Ouvrir l\'interface web de Music Assistant.';

  @override
  String get settingKioskAllowSendspinPlayerTitle => 'Lecteur flottant';

  @override
  String get settingKioskAllowSendspinPlayerDescription =>
      'Afficher ou masquer le lecteur flottant et ouvrir Lecture en cours.';

  @override
  String get settingKioskAllowScreensaverTitle =>
      'Démarrer l\'économiseur d\'écran';

  @override
  String get settingKioskAllowScreensaverDescription =>
      'Démarrer l\'économiseur d\'écran immédiatement.';

  @override
  String get settingKioskAllowHoldTitle => 'Mode maintien';

  @override
  String get settingKioskAllowHoldDescription =>
      'Activer ou désactiver le mode maintien.';

  @override
  String get settingKioskAllowLockdownTitle => 'Mode verrouillage';

  @override
  String get settingKioskAllowLockdownDescription =>
      'Verrouiller l\'écran jusqu\'au geste de sortie ou à un déverrouillage à distance.';

  @override
  String get settingKioskAllowThemeTitle => 'Sélecteur de thème';

  @override
  String get settingKioskAllowThemeDescription =>
      'Basculer entre les thèmes clair et sombre.';

  @override
  String get settingKioskAllowAppsTitle => 'Applications';

  @override
  String get settingKioskAllowAppsDescription =>
      'Ouvrir le lanceur d\'applications. Lorsque « Désactiver le bouton d\'accueil » est activé, le lancement d\'une application désépingle le kiosque jusqu\'à son retour.';

  @override
  String get kioskAllowedActions => 'Actions autorisées';

  @override
  String get kioskAllowedHelp =>
      'Quelles actions rapides le menu du kiosque propose';

  @override
  String get settingKioskAllowedAppsTitle => 'Applications autorisées';

  @override
  String get settingKioskAllowedAppsDescription =>
      'Les applications du lanceur proposées lorsque le mode kiosque est activé.';

  @override
  String get kioskAllowedAppsEmpty =>
      'Ajoutez d\'abord des applications dans Paramètres > Lanceur d\'applications.';

  @override
  String get settingKioskEnabledTitle => 'Activer le mode kiosque';

  @override
  String get settingKioskEnabledDescription =>
      'Verrouiller la tablette sur Kiosk Satellite. Le balayage du menu est remplacé par le geste de sortie, le bouton retour reste à l\'intérieur du kiosque, et les protections ci-dessous s\'arment.';

  @override
  String get settingKioskStartOnBootTitle =>
      'Lancer au démarrage de l\'appareil';

  @override
  String get settingKioskStartOnBootDescription =>
      'Lancer Kiosk Satellite lorsque l\'appareil s\'allume. Sur Android 10+, cela nécessite l\'autorisation d\'affichage par-dessus d\'autres applications ; Android la demande à la première activation.';

  @override
  String get settingKioskExitGestureTitle => 'Geste de sortie du kiosque';

  @override
  String get settingKioskExitGestureDescription =>
      'Des appuis rapides n\'importe où ouvrent le menu, après le code PIN s\'il en existe un. Les variantes avec maintien nécessitent de maintenir le dernier appui. Si le geste est désactivé, seule l\'administration à distance permet d\'accéder aux paramètres.';

  @override
  String get settingKioskPinTitle => 'Code PIN du mode kiosque';

  @override
  String get settingKioskPinDescription =>
      'Demandé après le geste de sortie avant l\'ouverture du menu. Laissez vide pour n\'avoir aucun code PIN.';

  @override
  String get settingKioskDisableStatusBarTitle => 'Désactiver la barre d\'état';

  @override
  String get settingKioskDisableStatusBarDescription =>
      'Empêcher d\'abaisser la barre d\'état grâce à un bouclier sur le bord supérieur de l\'écran. Nécessite l\'autorisation d\'affichage par-dessus d\'autres applications ; Android la demande à la première activation.';

  @override
  String get settingKioskDisableVolumeTitle =>
      'Désactiver les boutons de volume';

  @override
  String get settingKioskDisableVolumeDescription =>
      'Intercepter les touches de volume physiques.';

  @override
  String get settingKioskDisablePowerTitle =>
      'Désactiver le bouton d\'alimentation';

  @override
  String get settingKioskDisablePowerDescription =>
      'Android ne peut pas bloquer le bouton d\'alimentation : l\'écran se rallume donc aussitôt qu\'on appuie dessus. Éteindre l\'écran à distance fonctionne toujours.';

  @override
  String get settingKioskDisableHomeTitle => 'Désactiver le bouton d\'accueil';

  @override
  String get settingKioskDisableHomeDescription =>
      'Épingler l\'application avec l\'épinglage d\'écran Android, ce qui bloque les boutons Accueil et Applications récentes. Android demande une confirmation la première fois.';

  @override
  String get settingKioskDisableContextMenusTitle =>
      'Désactiver les menus contextuels';

  @override
  String get settingKioskDisableContextMenusDescription =>
      'Supprimer les menus d\'appui long et la sélection de texte dans la vue web.';

  @override
  String get settingKioskDisablePullRefreshTitle =>
      'Désactiver l\'actualisation par glissement';

  @override
  String get settingKioskDisablePullRefreshDescription =>
      'Ignorer le geste « tirer pour actualiser » tant que le mode kiosque est activé.';

  @override
  String get settingKioskDisableGesturesTitle => 'Désactiver les gestes';

  @override
  String get settingKioskDisableGesturesDescription =>
      'Ignorer les gestes de la page Gestes tant que le mode kiosque est activé.';

  @override
  String get settingKioskDisableGlanceActionsTitle =>
      'Désactiver les actions d\'appui d\'En un coup d\'œil';

  @override
  String get settingKioskDisableGlanceActionsDescription =>
      'Ignorer les actions d\'appui des entités d\'En un coup d\'œil tant que le mode kiosque est activé.';

  @override
  String get kioskGestureTaps5 => '5 appuis rapides';

  @override
  String get kioskGestureTaps7 => '7 appuis rapides';

  @override
  String get kioskGestureTaps5Hold =>
      '5 appuis rapides, en maintenant le dernier';

  @override
  String get kioskGestureTaps7Hold =>
      '7 appuis rapides, en maintenant le dernier';

  @override
  String get kioskGestureNone =>
      'Désactivé (administration à distance uniquement)';

  @override
  String get kioskGroundControlVisionMatch => 'Ground Control Vision Match';

  @override
  String get settingKioskFaceSkipPinTitle => 'Ignorer le code PIN pour';

  @override
  String get settingKioskFaceSkipPinDescription =>
      'Avec Personnes choisies, le menu s\'ouvre après le geste de sortie sans code PIN tant qu\'une des personnes choisies ci-dessous est reconnue devant le kiosque.';

  @override
  String get kioskFaceSkipPinNobody => 'Personne';

  @override
  String get kioskFaceSkipPinPeople => 'Personnes choisies';

  @override
  String get settingKioskFacePeopleTitle => 'Personnes';

  @override
  String get settingKioskFacePeopleDescription =>
      'Choisissez qui peut ignorer le code PIN. Si personne n\'est choisi, toute personne reconnue le peut.';

  @override
  String get kioskForeground =>
      'Kiosk Satellite peut se remettre lui-même au premier plan.';

  @override
  String get kioskOverlayMissing =>
      'Sans cela, le kiosque ne peut pas revenir au premier plan et le bouclier de verrouillage ne couvre que l\'application.';

  @override
  String get kioskGuardHeld =>
      'Le panneau de notifications et l\'écran des applications récentes se ferment d\'eux-mêmes tant que l\'écran est protégé.';

  @override
  String get kioskGuardMissing =>
      'Sans cela, le panneau de notifications et l\'écran des applications récentes restent accessibles. Activez Kiosk Satellite dans Accessibilité.';

  @override
  String get kioskOverlayRemote =>
      'Sans cela, le kiosque ne peut pas revenir au premier plan. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String get kioskGuardRemote =>
      'Sans cela, le panneau de notifications et l\'écran des applications récentes restent accessibles. Activez Kiosk Satellite dans Accessibilité sur la tablette.';

  @override
  String get kioskGrantDevice => 'Autoriser sur l\'appareil';

  @override
  String get kioskOpenSettingsDevice => 'Ouvrir les paramètres sur l\'appareil';

  @override
  String get settingLedEnabledTitle => 'Activer le contrôle des LED';

  @override
  String get settingLedEnabledDescription =>
      'Laisse Kiosk Satellite contrôler les voyants.';

  @override
  String get settingLedBrightnessTitle => 'Luminosité';

  @override
  String get settingLedBrightnessDescription =>
      'La luminosité globale des voyants. La luminosité de chaque groupe ci-dessous est un pourcentage de celle-ci.';

  @override
  String get settingLedAnimationsTitle => 'Animer les effets';

  @override
  String get settingLedAnimationsDescription =>
      'Fait tourner les arcs et fondre les pulsations. Désactivez-le pour que tous les effets soient fixes.';

  @override
  String get settingLedIdleEnabledTitle => 'S\'allumer au repos';

  @override
  String get settingLedIdleEnabledDescription =>
      'Reste allumé tant que rien d\'autre ne s\'affiche.';

  @override
  String get settingLedIdleBrightnessTitle => 'Luminosité';

  @override
  String get settingLedIdleBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedIdleLightColorTitle => 'Couleur';

  @override
  String get settingLedIdleLightColorDescription =>
      'La couleur des voyants pour ceci.';

  @override
  String get settingLedIdleStyleTitle => 'Effet';

  @override
  String get settingLedIdleStyleDescription =>
      'Comment les voyants s’affichent au repos.';

  @override
  String get settingLedIdleStyleOptionSolid => 'Fixe';

  @override
  String get settingLedIdleStyleOptionBreathe => 'Respiration';

  @override
  String get settingLedIdleStyleOptionPulse => 'Pulsation';

  @override
  String get settingLedIdleStyleOptionHeartbeat => 'Battement de cœur';

  @override
  String get settingLedIdleStyleOptionWave => 'Vague';

  @override
  String get settingLedIdleStyleOptionShimmer => 'Miroitement';

  @override
  String get settingLedIdleStyleOptionSparkle => 'Scintillement';

  @override
  String get settingLedIdleStyleOptionFlicker => 'Vacillement';

  @override
  String get settingLedIdleStyleOptionComet => 'Comète';

  @override
  String get settingLedIdleStyleOptionMarquee => 'Chenillard';

  @override
  String get settingLedIdleStyleOptionSweep => 'Balayage';

  @override
  String get settingLedIdleStyleOptionFan => 'Ventilateur';

  @override
  String get settingLedIdleStyleOptionFill => 'Remplissage';

  @override
  String get settingLedIdleStyleOptionTwinOrbit => 'Double orbite';

  @override
  String get settingLedIdleStyleOptionPendulum => 'Pendule';

  @override
  String get settingLedIdleStyleOptionRainbow => 'Arc-en-ciel';

  @override
  String get settingLedIdleStyleOptionColorCycle => 'Cycle de couleurs';

  @override
  String get settingLedIdleStyleOptionRainbowComet => 'Comète arc-en-ciel';

  @override
  String get settingLedIdleStyleOptionRainbowSparkle =>
      'Scintillement arc-en-ciel';

  @override
  String get settingLedIdleStyleOptionCandlelight => 'Lueur de bougie';

  @override
  String get settingLedIdleStyleOptionCampfire => 'Feu de camp';

  @override
  String get settingLedIdleStyleOptionLava => 'Lave';

  @override
  String get settingLedIdleStyleOptionNorthernLights => 'Aurore boréale';

  @override
  String get settingLedIdleStyleOptionSunset => 'Coucher de soleil';

  @override
  String get settingLedIdleStyleOptionOcean => 'Océan';

  @override
  String get settingLedIdleStyleOptionFrost => 'Givre';

  @override
  String get settingLedIdleStyleOptionForest => 'Forêt';

  @override
  String get settingLedIdleStyleOptionCandyCane => 'Sucre d\'orge';

  @override
  String get settingLedIdleStyleOptionHoliday => 'Fêtes';

  @override
  String get settingLedIdleStyleOptionNeon => 'Néon';

  @override
  String get settingLedVoiceEnabledTitle => 'Afficher l\'activité vocale';

  @override
  String get settingLedVoiceEnabledDescription =>
      'S\'allume pendant que Voice Satellite écoute, réfléchit et répond.';

  @override
  String get settingLedVoiceBrightnessTitle => 'Luminosité';

  @override
  String get settingLedVoiceBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedVoiceLightColorTitle => 'Couleur';

  @override
  String get settingLedVoiceLightColorDescription =>
      'Sous un arc qui tourne pendant l\'écoute, alterne pendant la réflexion et fond pendant la réponse.';

  @override
  String get settingLedVoiceAccentColorTitle => 'Couleur d\'accent';

  @override
  String get settingLedVoiceAccentColorDescription =>
      'L\'arc qui tourne autour des voyants.';

  @override
  String get settingLedVoiceMutedTitle => 'Afficher en sourdine';

  @override
  String get settingLedVoiceMutedDescription =>
      'Reste allumé tant que Voice Satellite est en sourdine.';

  @override
  String get settingLedVoiceMutedColorTitle => 'Couleur en sourdine';

  @override
  String get settingLedVoiceMutedColorDescription =>
      'La couleur des voyants en sourdine.';

  @override
  String get settingLedTimersEnabledTitle => 'Afficher les minuteurs';

  @override
  String get settingLedTimersEnabledDescription =>
      'Pulse pendant qu\'un minuteur sonne.';

  @override
  String get settingLedTimersBrightnessTitle => 'Luminosité';

  @override
  String get settingLedTimersBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedTimersLightColorTitle => 'Couleur';

  @override
  String get settingLedTimersLightColorDescription =>
      'La couleur des voyants pour ceci.';

  @override
  String get settingLedTimersCountdownTitle => 'Afficher le compte à rebours';

  @override
  String get settingLedTimersCountdownDescription =>
      'Les voyants s\'éteignent un par un à mesure que le prochain minuteur s\'écoule.';

  @override
  String get settingLedAlarmsEnabledTitle => 'Afficher les alarmes';

  @override
  String get settingLedAlarmsEnabledDescription =>
      'Pulse pendant qu\'une alarme sonne.';

  @override
  String get settingLedAlarmsBrightnessTitle => 'Luminosité';

  @override
  String get settingLedAlarmsBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedAlarmsLightColorTitle => 'Couleur';

  @override
  String get settingLedAlarmsLightColorDescription =>
      'La couleur des voyants pour ceci.';

  @override
  String get settingLedIntercomEnabledTitle =>
      'Afficher les appels de l\'interphone';

  @override
  String get settingLedIntercomEnabledDescription =>
      'Pulse pendant qu\'un appel sonne et tourne pendant qu\'il est en cours.';

  @override
  String get settingLedIntercomBrightnessTitle => 'Luminosité';

  @override
  String get settingLedIntercomBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedIntercomLightColorTitle => 'Couleur';

  @override
  String get settingLedIntercomLightColorDescription =>
      'La couleur des voyants pour ceci.';

  @override
  String get settingLedNotificationsEnabledTitle =>
      'Afficher les notifications';

  @override
  String get settingLedNotificationsEnabledDescription =>
      'Pulse lentement tant qu\'une notification attend.';

  @override
  String get settingLedNotificationsBrightnessTitle => 'Luminosité';

  @override
  String get settingLedNotificationsBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedNotificationsLightColorTitle => 'Couleur';

  @override
  String get settingLedNotificationsLightColorDescription =>
      'La couleur des voyants pour ceci.';

  @override
  String get settingLedMediaEnabledTitle => 'Afficher la musique';

  @override
  String get settingLedMediaEnabledDescription =>
      'S\'allume pendant que de la musique joue sur cet appareil.';

  @override
  String get settingLedMediaBrightnessTitle => 'Luminosité';

  @override
  String get settingLedMediaBrightnessDescription =>
      'La luminosité des voyants pour ceci.';

  @override
  String get settingLedMediaLightColorTitle => 'Couleur';

  @override
  String get settingLedMediaLightColorDescription =>
      'La couleur des voyants pour ceci.';

  @override
  String get settingLedMediaStyleTitle => 'Effet';

  @override
  String get settingLedMediaStyleDescription =>
      'Comment les voyants montrent la musique.';

  @override
  String get settingLedMediaStyleOptionSolid => 'Fixe';

  @override
  String get settingLedMediaStyleOptionBreathe => 'Respiration';

  @override
  String get settingLockdownEnabledTitle => 'Activer le mode verrouillage';

  @override
  String get settingLockdownEnabledDescription =>
      'Désactive les interactions à l\'écran jusqu\'à ce que le mode soit désactivé depuis Home Assistant ou via le geste de sortie.';

  @override
  String get settingLockdownAutoUnlockMinutesTitle =>
      'Déverrouiller automatiquement après';

  @override
  String get settingLockdownAutoUnlockMinutesDescription =>
      'Désactive le mode verrouillage après ce délai lorsqu\'il est lancé depuis le menu du kiosque. Mettez 0 pour rester verrouillé.';

  @override
  String get settingLockdownBlackoutTitle => 'Écran noir';

  @override
  String get settingLockdownBlackoutDescription =>
      'Rend l\'écran noir tant qu\'il est verrouillé.';

  @override
  String get settingLockdownAllowScreensaverTitle =>
      'Autoriser l\'économiseur d\'écran';

  @override
  String get settingLockdownAllowScreensaverDescription =>
      'Permet à l\'économiseur d\'écran de fonctionner pendant le verrouillage. L\'option « Fermer sur mouvement » reste désactivée tant que le verrouillage n\'est pas levé.';

  @override
  String get settingLockdownAllowGlanceTitle =>
      'Autoriser les actions d\'appui d\'En un coup d\'œil';

  @override
  String get settingLockdownAllowGlanceDescription =>
      'Permet aux entités d\'En un coup d\'œil d\'exécuter leurs actions d\'appui sur l\'économiseur d\'écran pendant le verrouillage. Le reste de l\'écran reste verrouillé.';

  @override
  String get settingLockdownAllowVoiceTitle => 'Autoriser Voice Satellite';

  @override
  String get settingLockdownAllowVoiceDescription =>
      'Continue d\'écouter le mot de réveil pendant le verrouillage. Les touchers restent bloqués.';

  @override
  String get settingLockdownExitGestureTitle =>
      'Geste de sortie du verrouillage';

  @override
  String get settingLockdownExitGestureDescription =>
      'Des appuis rapides n\'importe où désactivent le mode verrouillage, après le code PIN du kiosque s\'il en existe un. Les variantes avec maintien nécessitent de maintenir le dernier appui. Si le geste est désactivé, le verrouillage ne peut être levé que depuis l\'administration à distance ou Home Assistant.';

  @override
  String get lockdownGestureNone => 'Désactivé (à distance uniquement)';

  @override
  String get lockdownExplanation =>
      'Le mode verrouillage rend le tableau de bord non interactif, arme toutes les protections du mode kiosque sans modifier vos paramètres de mode kiosque, et coupe la détection du mot de réveil tant qu\'il est activé. Avec la protection de l\'interface système activée (ci-dessus), le panneau de notifications et l\'écran des applications récentes sont également bloqués. Home Assistant reçoit un interrupteur Mode verrouillage via ESPHome.';

  @override
  String get lockdownSearch =>
      'Bouclier tactile configurable depuis l\'administration à distance. Ses autorisations se trouvent sous Autorisations système requises.';

  @override
  String get settingLockdownFaceDisableTitle =>
      'Désactiver le mode verrouillage pour';

  @override
  String get settingLockdownFaceDisableDescription =>
      'Avec Personnes choisies, le mode verrouillage est désactivé quand une des personnes choisies ci-dessous est reconnue devant le kiosque. Laissez Personne si vous verrouillez l\'écran pour le nettoyer.';

  @override
  String get settingLockdownFacePeopleDescription =>
      'Choisissez pour qui le mode verrouillage est désactivé. Si personne n\'est choisi, il est désactivé pour toute personne reconnue.';

  @override
  String get settingLockdownFaceRelockTitle => 'Réactiver le mode verrouillage';

  @override
  String get settingLockdownFaceRelockDescription =>
      'Réactive le mode verrouillage 10 secondes après qu\'aucune des personnes choisies n\'est plus visible.';

  @override
  String get lockdownOverlayHeld =>
      'Le bouclier de verrouillage peut couvrir tout l\'écran.';

  @override
  String get lockdownOverlayMissing =>
      'Sans cela, le bouclier ne couvre que l\'application. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String get lockdownPermissionsSearch =>
      'Les autorisations dont les protections du verrouillage ont besoin.';

  @override
  String get settingAirplayEnabledTitle => 'Activer le récepteur AirPlay';

  @override
  String get settingAirplayEnabledDescription =>
      'L\'appareil apparaît comme une enceinte AirPlay dans le menu AirPlay d\'un iPhone, d\'un iPad ou d\'un Mac.';

  @override
  String get settingAirplayNameTitle => 'Nom de l\'enceinte';

  @override
  String get settingAirplayNameDescription =>
      'Le nom dans le menu AirPlay. Vide, le nom de l\'appareil est utilisé.';

  @override
  String get settingAirplaySenderVolumeTitle =>
      'Suivre le volume de l\'émetteur';

  @override
  String get settingAirplaySenderVolumeDescription =>
      'Le réglage du volume de l\'iPhone, de l\'iPad ou du Mac change le volume de cet appareil. Si l\'option est désactivée, seul le volume de cet appareil compte.';

  @override
  String get settingAirplaySyncOffsetDescription =>
      'Une valeur négative fait jouer cet appareil plus tôt, pour caler le son sur la vidéo de l\'émetteur. S\'applique en direct.';

  @override
  String get settingAirplayTakeoverTitle =>
      'Laisser un autre émetteur prendre la main';

  @override
  String get settingAirplayTakeoverDescription =>
      'Un deuxième iPhone, iPad ou Mac peut prendre la main pendant qu\'un autre joue. Si l\'option est désactivée, il doit attendre que le premier se déconnecte.';

  @override
  String get mediaAirplayHint =>
      'Lire l\'audio d\'un iPhone, d\'un iPad ou d\'un Mac';

  @override
  String get mediaCacheTitle => 'Cache des pochettes d\'album';

  @override
  String get mediaCacheReadFailed => 'Impossible de lire la taille du cache.';

  @override
  String get mediaCacheClearFailed => 'Impossible de vider le cache.';

  @override
  String get mediaCacheChecking => 'Vérification de la taille du cache...';

  @override
  String get mediaCacheClearing => 'Suppression...';

  @override
  String mediaCacheUsage(String used, String limit) {
    return '$used utilisés sur $limit. Les miniatures de la file d\'attente sont mises en cache automatiquement.';
  }

  @override
  String get settingSendspinShowPlayerTitle => 'Afficher le lecteur flottant';

  @override
  String get settingSendspinShowPlayerDescription =>
      'Pendant la lecture, afficher une petite fenêtre de lecture en cours par-dessus le tableau de bord avec la pochette, les infos du morceau et la progression. Déplacez-la où vous voulez ; sa position est mémorisée.';

  @override
  String get settingSendspinPlayerSizeTitle => 'Taille du lecteur';

  @override
  String get settingSendspinPlayerSizeDescription =>
      'Compact : petite fenêtre de lecture en cours, discrète. Grand : ajoute des boutons précédent, lecture/pause et suivant adaptés à une utilisation tactile, pour contrôler tout le groupe de lecture.';

  @override
  String get settingSendspinPausedHideMinutesTitle =>
      'Masquer le lecteur en pause après';

  @override
  String get settingSendspinPausedHideMinutesDescription =>
      'Durée d\'affichage à l\'écran d\'un lecteur en pause. S\'applique au lecteur flottant comme à la vue Lecture en cours.';

  @override
  String get settingSendspinDismissKeepsPlayingTitle =>
      'Continuer la lecture une fois fermé';

  @override
  String get settingSendspinDismissKeepsPlayingDescription =>
      'Écarter le lecteur flottant d\'un geste le masque sans arrêter la musique.';

  @override
  String get mediaFloatingPage => 'Lecteur flottant';

  @override
  String get mediaFloatingHint =>
      'La petite carte par-dessus le tableau de bord';

  @override
  String get mediaCompact => 'Compact';

  @override
  String get mediaLargeControls => 'Grand avec contrôles';

  @override
  String get settingSendspinPlayerSourceTitle => 'Source du lecteur';

  @override
  String get settingSendspinPlayerSourceDescription =>
      'Ce que le lecteur flottant et Lecture en cours affichent et contrôlent : cet appareil ou un lecteur ailleurs.';

  @override
  String get settingSendspinPlayerTitle => 'Lecteur';

  @override
  String get settingSendspinPlayerDescription =>
      'Le lecteur de cette source à afficher et contrôler.';

  @override
  String get settingSendspinShowBluetoothTitle => 'Afficher le Bluetooth';

  @override
  String get settingSendspinShowBluetoothDescription =>
      'Afficher l\'activité dans le lecteur multimédia quand l\'entrée Bluetooth est active.';

  @override
  String get settingSendspinDuckPercentTitle =>
      'Baisser le volume pendant les interactions vocales';

  @override
  String get settingSendspinDuckPercentDescription =>
      'La musique descend à cette proportion de son volume pendant les interactions vocales et les appels d\'interphone, puis remonte.';

  @override
  String get settingSendspinEsphomeEntitiesTitle =>
      'Exposer les entités ESPHome';

  @override
  String get settingSendspinEsphomeEntitiesDescription =>
      'Boutons lecture, pause, suivant et précédent pour le lecteur suivi dans Home Assistant, avec son état, son titre, son artiste et sa source comme capteurs.';

  @override
  String get settingSendspinVolumeKeysTitle =>
      'Les boutons de volume contrôlent le lecteur';

  @override
  String get settingSendspinVolumeKeysGroupDescription =>
      'Les boutons de volume de cet appareil modifient le volume du lecteur suivi plutôt que le sien. Tant que cet appareil joue au sein d\'un groupe, ils règlent le volume du groupe. Uniquement tant que la vue Lecture en cours est à l\'écran, ou tant que le lecteur joue.';

  @override
  String get settingSendspinVolumeKeyStepTitle => 'Pas des boutons de volume';

  @override
  String get settingSendspinVolumeKeyStepDescription =>
      'Variation de volume produite par un appui sur un bouton de volume.';

  @override
  String get mediaIntro =>
      'Le lecteur flottant et Lecture en cours ne s\'affichent que lorsque le lecteur choisi lit un morceau ou a une file d\'attente chargée. Sans lecture ni file d\'attente, aucun des deux n\'apparaît.';

  @override
  String get mediaThisDevice => 'Cet appareil';

  @override
  String get mediaOff => 'Désactivé';

  @override
  String get mediaKeysNowPlaying => 'Tant que Lecture en cours est affichée';

  @override
  String get mediaKeysPlaying => 'Tant que le lecteur joue';

  @override
  String get mediaAnotherPlayer => 'un autre lecteur';

  @override
  String mediaOfflineSendspin(String player) {
    return 'Le lecteur Sendspin reste hors ligne tant que $player est sélectionné.';
  }

  @override
  String mediaOfflineAirplay(String player) {
    return 'Le récepteur AirPlay reste désactivé tant que $player est sélectionné.';
  }

  @override
  String mediaOfflineBoth(String player) {
    return 'Le lecteur Sendspin et le récepteur AirPlay restent hors ligne tant que $player est sélectionné.';
  }

  @override
  String get settingSendspinLyricsEnabledTitle => 'Activer les paroles';

  @override
  String get settingSendspinLyricsEnabledDescription =>
      'Paroles synchronisées sur la vue Lecture en cours, pour toutes les sources de lecture.';

  @override
  String get settingSendspinLyricsSourceTitle => 'Source des paroles';

  @override
  String get settingSendspinLyricsSourceDescription =>
      'D\'où proviennent les paroles. Music Assistant nécessite l\'adresse du serveur et le jeton sur sa page.';

  @override
  String get settingSendspinLyricsFallbackTitle => 'Repli sur Music Assistant';

  @override
  String get settingSendspinLyricsFallbackDescription =>
      'Si LRCLIB est injoignable, Music Assistant est interrogé à la place. Nécessite la connexion à Music Assistant.';

  @override
  String get settingSendspinLyricsOffsetTitle => 'Synchronisation des paroles';

  @override
  String get settingSendspinLyricsOffsetDescription =>
      'Décaler les paroles par rapport à la musique. Une valeur positive affiche chaque ligne plus tôt, une valeur négative plus tard. Utile pour corriger les morceaux dont les paroles sont systématiquement décalées.';

  @override
  String get mediaLyricsPage => 'Paroles';

  @override
  String get mediaLyricsHint =>
      'Paroles synchronisées, leur source et leur synchronisation';

  @override
  String get settingSendspinMaUrlTitle => 'Adresse du serveur';

  @override
  String get settingSendspinMaUrlDescription =>
      'L\'adresse du serveur Music Assistant, telle qu\'affichée par son interface web. Généralement https et port 8095.';

  @override
  String get settingSendspinMaTokenTitle => 'Jeton d\'authentification';

  @override
  String get settingSendspinMaTokenDescription =>
      'Un jeton de longue durée provenant de Music Assistant (Paramètres, puis Utilisateurs). Un accès en lecture suffit pour les paroles ; le raccourci du menu du kiosque ouvre l\'interface web avec l\'identité du titulaire du jeton.';

  @override
  String get settingSendspinMaOpenFullscreenTitle =>
      'Ouvrir directement sur Lecture en cours';

  @override
  String get settingSendspinMaOpenFullscreenDescription =>
      'Ouvrir le lecteur plein écran de Music Assistant depuis le menu du kiosque ou le geste Ouvrir Music Assistant.';

  @override
  String get settingSendspinMaAutoCloseTitle => 'Fermer après inactivité';

  @override
  String get settingSendspinMaAutoCloseDescription =>
      'Revenir au tableau de bord quand personne n\'a touché la page Music Assistant pendant cette durée. Zéro la laisse ouverte jusqu\'à sa fermeture.';

  @override
  String get settingSendspinMaHideCloseTitle =>
      'Masquer le bouton de fermeture';

  @override
  String get settingSendspinMaHideCloseDescription =>
      'Le bouton de fermeture flottant peut se superposer aux propres contrôles de Music Assistant, comme le menu Lecture en cours. Sans lui, fermez avec le bouton retour ou via le menu tiroir du kiosque.';

  @override
  String get settingSendspinMaZoomDescription =>
      'Met à l\'échelle l\'ensemble de la page Music Assistant.';

  @override
  String get mediaMaHint => 'Serveur, jeton, raccourci du menu du kiosque';

  @override
  String get mediaKioskMenu => 'Menu du kiosque';

  @override
  String get mediaValidateConnection => 'Valider la connexion';

  @override
  String get mediaValidate => 'Valider';

  @override
  String get mediaChecking => 'Vérification…';

  @override
  String get mediaConnected => 'Connecté';

  @override
  String mediaConnectedVersion(String version) {
    return 'Connecté à Music Assistant $version';
  }

  @override
  String get mediaValidateHint =>
      'Vérifiez l\'adresse et le jeton avant d\'activer le raccourci ou les paroles.';

  @override
  String get mediaDeviceNoAnswer => 'L\'appareil n\'a pas répondu.';

  @override
  String get mediaValidationFailed => 'Échec de la validation.';

  @override
  String get mediaNoAddress => 'Aucune adresse de serveur définie.';

  @override
  String get mediaNoToken => 'Aucun jeton d\'authentification défini.';

  @override
  String get mediaTimeout => 'Music Assistant n\'a pas répondu à temps.';

  @override
  String mediaUnreachable(String host, String error) {
    return 'Impossible de joindre $host : $error';
  }

  @override
  String get mediaServerClosed => 'le serveur a fermé la connexion';

  @override
  String get settingSendspinFullscreenControlsTitle =>
      'Afficher les contrôles multimédias';

  @override
  String get settingSendspinFullscreenControlsDescription =>
      'Boutons précédent, lecture/pause et suivant ainsi qu\'une barre de progression sur la vue Lecture en cours. Lorsque les contrôles sont affichés, un bouton de fermeture remplace l\'appui n\'importe où pour fermer la vue.';

  @override
  String get settingSendspinFullscreenTextScaleTitle => 'Échelle du texte';

  @override
  String get settingSendspinFullscreenTextScaleDescription =>
      'Taille du titre du morceau, de l\'artiste, de l\'album, des paroles et du texte de la file d\'attente. S\'applique aux deux dispositions, y compris lorsque la vue est affichée à côté de l\'économiseur d\'écran. La pochette s\'ajuste pour laisser de la place au texte.';

  @override
  String get settingSendspinFullscreenButtonScaleTitle => 'Échelle des boutons';

  @override
  String get settingSendspinFullscreenButtonScaleDescription =>
      'Taille des boutons de lecture et de la barre de progression, indépendante de la taille du texte. S\'applique aux deux dispositions, y compris lorsque la vue est affichée à côté de l\'économiseur d\'écran. Les contrôles s\'adaptent à l\'espace disponible dans le lecteur.';

  @override
  String get settingSendspinFullscreenLayoutTitle => 'Mode de disposition';

  @override
  String get settingSendspinFullscreenLayoutDescription =>
      'Façon dont Lecture en cours dispose la pochette, les détails du morceau et les contrôles. Horizontal les répartit en deux moitiés, gauche et droite. Pochette seule remplit l\'écran avec la pochette et affiche les détails du morceau et les contrôles pendant quelques secondes après un appui, puis passe en Vertical tant que les paroles ou la file d\'attente sont ouvertes. Ignoré tant que Lecture en cours est affichée aux côtés d\'un économiseur d\'écran.';

  @override
  String get mediaLayoutVertical => 'Vertical';

  @override
  String get mediaLayoutHorizontal => 'Horizontal';

  @override
  String get mediaLayoutArtOnly => 'Pochette seule';

  @override
  String get settingSendspinFullscreenDoubleTapTitle =>
      'Double appui pour fermer';

  @override
  String get settingSendspinFullscreenDoubleTapDescription =>
      'Un double appui n\'importe où sur la vue Lecture en cours la ferme. Le bouton de fermeture ne sera pas affiché. Ignoré tant que Lecture en cours est affichée aux côtés d\'un économiseur d\'écran.';

  @override
  String get settingSendspinFullscreenCloseButtonTitle =>
      'Toujours afficher le bouton de fermeture';

  @override
  String get settingSendspinFullscreenCloseButtonDescription =>
      'Affiche le bouton de fermeture même quand Double appui pour fermer est activé.';

  @override
  String get settingSendspinFullscreenOnPlayTitle =>
      'Lancer Lecture en cours quand la musique démarre';

  @override
  String get settingSendspinFullscreenOnPlayDescription =>
      'Ouvrir la vue Lecture en cours dès le début de la lecture au lieu d\'attendre le délai de l\'économiseur d\'écran.';

  @override
  String get settingSendspinFullscreenMotionTitle =>
      'Fermer « Lecture en cours » sur mouvement';

  @override
  String get settingSendspinFullscreenMotionDescription =>
      'Permettre au mouvement de fermer Lecture en cours comme un économiseur d\'écran classique. Si l\'option est désactivée, seul un appui sur l\'écran la ferme, afin qu\'un simple passage n\'interrompe pas l\'affichage de la musique. Ignoré tant que Lecture en cours est affichée aux côtés d\'un économiseur d\'écran.';

  @override
  String get settingSendspinFullscreenReturnTitle => 'Après la fermeture';

  @override
  String get settingSendspinFullscreenReturnDescription =>
      'La vue du tableau de bord affichée après la fermeture de Lecture en cours. Par défaut suit Revenir à la vue d\'accueil du tableau de bord.';

  @override
  String get mediaReturnLastView => 'Dernière vue';

  @override
  String get mediaReturnChosenView => 'Vue choisie';

  @override
  String get settingSendspinFullscreenReturnViewTitle =>
      'Vue du tableau de bord';

  @override
  String get settingSendspinFullscreenReturnViewDescription =>
      'La vue affichée après la fermeture de Lecture en cours.';

  @override
  String get settingSendspinSpeakerPillTitle =>
      'Afficher la pastille de sélection des enceintes';

  @override
  String get settingSendspinSpeakerPillDescription =>
      'Affiche la sélection des enceintes pendant 5 secondes après une interaction avec l\'écran. Ajoutez ou retirez des enceintes du groupe actuel.';

  @override
  String get settingSendspinSpeakerPillPlayersTitle =>
      'Filtrer la pastille de sélection des enceintes';

  @override
  String get settingSendspinSpeakerPillPlayersDescription =>
      'Seules ces enceintes apparaissent dans la pastille. Les enceintes déjà dans le groupe apparaissent toujours.';

  @override
  String get settingSendspinAudioQualityTitle => 'Afficher la qualité audio';

  @override
  String get settingSendspinAudioQualityDescription =>
      'Affiche le format, la profondeur de bits, la fréquence d\'échantillonnage, le débit et la source du titre en cours en bas de Lecture en cours. Nécessite Music Assistant.';

  @override
  String get mediaAllSpeakers => 'Toutes les enceintes';

  @override
  String get settingSendspinQueueArtTitle =>
      'Afficher la pochette dans la file d\'attente';

  @override
  String get settingSendspinQueueArtDescription =>
      'Une pochette sur chaque ligne du panneau de file d\'attente.';

  @override
  String get mediaNowPlayingHint => 'Vue plein écran pendant la lecture';

  @override
  String get mediaInterfaceHeading => 'Interface utilisateur';

  @override
  String get settingSendspinFullscreenTitle =>
      '« Lecture en cours » au lieu de l\'économiseur d\'écran';

  @override
  String get settingSendspinFullscreenDescription =>
      'Pendant la lecture, l\'économiseur d\'écran devient une vue Lecture en cours plein écran avec la pochette de l\'album. Sans lecture en cours, l\'économiseur d\'écran habituel s\'exécute.';

  @override
  String get settingSendspinFullscreenSplitTitle =>
      'Afficher aux côtés de l\'économiseur d\'écran';

  @override
  String get settingSendspinFullscreenSplitDescription =>
      'Garder l\'économiseur d\'écran visible à côté de Lecture en cours. Les écrans en portrait empilent l\'économiseur d\'écran au-dessus du lecteur. Les petits écrans conservent le lecteur plein écran.';

  @override
  String get settingSendspinFullscreenPhotoFillTitle => 'Remplir l\'écran';

  @override
  String get settingSendspinFullscreenPhotoFillDescription =>
      'Remplacer le remplissage des photos tant que l\'économiseur d\'écran partage l\'affichage avec Lecture en cours. « Par défaut » utilise le paramètre propre à chaque économiseur d\'écran. « Désactivé » garde la photo entière entre des bandes noires. « Intelligent » agrandit les photos dont la forme est proche de celle de l\'écran et encadre les autres sur un arrière-plan flouté. « Toujours » agrandit chaque photo en coupant ce qui dépasse.';

  @override
  String get settingSendspinFullscreenOverrideBrightnessTitle =>
      'Remplacer la luminosité de l\'économiseur d\'écran';

  @override
  String get settingSendspinFullscreenOverrideBrightnessDescription =>
      'Utiliser la luminosité normale de l\'écran au lieu de celle de l\'économiseur d\'écran lorsque Lecture en cours s\'affiche aux côtés d\'un économiseur d\'écran. Ceci remplace aussi la luminosité programmée de l\'économiseur d\'écran.';

  @override
  String get mediaScreensaverHeading => 'Économiseur d\'écran';

  @override
  String get mediaDefaultFill => 'Par défaut';

  @override
  String get mediaFillOff => 'Désactivé';

  @override
  String get mediaFillSmart => 'Intelligent';

  @override
  String get mediaFillAlways => 'Toujours';

  @override
  String get settingSendspinFullscreenSplitHideArtTitle =>
      'Masquer la pochette';

  @override
  String get settingSendspinFullscreenSplitHideArtDescription =>
      'Afficher uniquement les détails du morceau et les commandes lorsque Lecture en cours s\'affiche aux côtés d\'un économiseur d\'écran.';

  @override
  String get settingSendspinFullscreenSplitHideLyricsTitle =>
      'Masquer les paroles';

  @override
  String get settingSendspinFullscreenSplitHideLyricsDescription =>
      'Retirer le bouton des paroles et les paroles lorsque Lecture en cours s\'affiche aux côtés d\'un économiseur d\'écran.';

  @override
  String get mediaPickPlayer => 'Choisir un lecteur';

  @override
  String get mediaMaPlayer => 'Lecteur Music Assistant';

  @override
  String get mediaHaPlayer => 'Lecteur multimédia Home Assistant';

  @override
  String get mediaSonosRoom => 'Pièce Sonos';

  @override
  String get mediaSearchPlayers => 'Rechercher des lecteurs';

  @override
  String get mediaOffline => 'Hors ligne';

  @override
  String mediaOfflineName(String name) {
    return '$name (hors ligne)';
  }

  @override
  String get mediaSetUpMa =>
      'Configurez Music Assistant pour lister ses lecteurs.';

  @override
  String get mediaSetUpHa =>
      'Connectez Home Assistant pour lister ses lecteurs multimédias.';

  @override
  String get mediaSetUpSonos =>
      'Aucune enceinte Sonos connue pour l\'instant. Trouvez-en une ou ajoutez-en une sur la page Sonos.';

  @override
  String mediaHaFailed(String error) {
    return 'Home Assistant n\'a pas répondu : $error';
  }

  @override
  String get mediaSaveFailed => 'Impossible d\'enregistrer le lecteur.';

  @override
  String get mediaSelectFailed => 'Impossible de sélectionner le lecteur';

  @override
  String get mediaNotificationAccessRemote =>
      'Sans cela, Android ne liste aucune session multimédia, donc Lecture en cours ne peut pas suivre les applications qui diffusent sur cet appareil. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String get mediaLocalMediaSession => 'Session multimédia locale';

  @override
  String get settingSendspinEnabledTitle => 'Activer le lecteur Sendspin';

  @override
  String get settingSendspinEnabledDescription =>
      'Transformer cet appareil en lecteur Sendspin synchronisé. Il apparaît dans Music Assistant sous le nom de l\'appareil, synchronisé avec chaque autre enceinte Sendspin.';

  @override
  String get settingSendspinServerTitle => 'Serveur';

  @override
  String get settingSendspinServerDescription =>
      'Adresse du serveur Sendspin, par exemple 192.168.1.10:8927. Laissez vide pour trouver automatiquement le serveur sur le réseau.';

  @override
  String get settingSendspinCodecTitle => 'Codec audio préféré';

  @override
  String get settingSendspinCodecDescription =>
      'FLAC est sans perte et idéal sur Wi-Fi ou Ethernet. Le serveur fait le choix final parmi ce que cet appareil propose.';

  @override
  String get settingSendspinSyncOffsetTitle =>
      'Décalage de synchronisation audio (ms)';

  @override
  String get settingSendspinSyncOffsetDescription =>
      'Une valeur négative fait jouer cet appareil plus tôt, pour les enceintes en retard sur le groupe (Bluetooth). Réglez à l\'oreille ; s\'applique en direct.';

  @override
  String get settingSendspinGroupVolumeDescription =>
      'Tant que cet appareil joue au sein d\'un groupe, le curseur de volume règle le volume de tout le groupe. Si l\'option est désactivée, seul le volume de cet appareil est modifié. Nécessite la connexion à Music Assistant.';

  @override
  String get settingSendspinMasterVolumeTitle =>
      'Contrôler le volume de l\'appareil';

  @override
  String get settingSendspinMasterVolumeDescription =>
      'Music Assistant règle le volume que modifient les boutons de volume, au lieu du volume multimédia. Les sons de l\'assistant le suivent aussi.';

  @override
  String get mediaSendspinPage => 'Lecteur Sendspin';

  @override
  String get mediaSendspinHint =>
      'Faire de cet appareil un lecteur Music Assistant synchronisé';

  @override
  String get mediaFlac => 'FLAC (sans perte)';

  @override
  String get mediaOpus => 'Opus (efficace)';

  @override
  String get mediaPcm => 'PCM (non compressé)';

  @override
  String get settingSendspinSonosGroupVolumeTitle =>
      'Ajuster le volume du groupe';

  @override
  String get settingSendspinSonosGroupVolumeDescription =>
      'Tant que la pièce suivie joue au sein d\'un groupe, le curseur de volume règle le volume de tout le groupe. Si l\'option est désactivée, seul le volume de cette pièce est modifié.';

  @override
  String get settingSendspinSonosInputsTitle => 'Afficher TV et entrée ligne';

  @override
  String get settingSendspinSonosInputsDescription =>
      'Afficher l\'activité dans le lecteur multimédia quand les entrées eARC ou ligne sont actives.';

  @override
  String get mediaSonosHint =>
      'Enceintes sur le réseau, en ajouter une par adresse';

  @override
  String get mediaSonosSpeakers => 'Enceintes';

  @override
  String get mediaSonosNoneFound => 'Aucun Sonos trouvé';

  @override
  String get mediaSonosDiscoveryEmpty =>
      'Aucune enceinte n\'a répondu sur ce réseau. Ajoutez-en une par adresse.';

  @override
  String get mediaSonosAddTitle => 'Ajouter un Sonos par adresse';

  @override
  String get mediaSonosLooking => 'Recherche…';

  @override
  String get mediaSonosEmpty => 'Aucune enceinte pour l\'instant';

  @override
  String get mediaSonosEmptyHelp =>
      'Recherchez sur ce réseau ou ajoutez une enceinte par son adresse.';

  @override
  String get mediaSonosForget => 'Oublier';

  @override
  String get mediaSonosSearchTitle => 'Rechercher sur le réseau';

  @override
  String get mediaSonosSearchHelp =>
      'Trouve les enceintes Sonos sur ce réseau. Les enceintes doivent être sur le même VLAN que cet appareil pour être détectées automatiquement.';

  @override
  String get mediaSonosSearch => 'Rechercher';

  @override
  String get mediaSonosSearching => 'Recherche…';

  @override
  String get mediaSonosAddAddress => 'Ajouter par adresse';

  @override
  String get mediaSonosAddressHelp =>
      'L\'adresse de l\'enceinte sur le réseau. Toutes les enceintes du foyer Sonos sont ajoutées à partir de celle-ci.';

  @override
  String get mediaSonosPickRoom =>
      'Choisissez une pièce dans Source du lecteur, Sonos.';

  @override
  String get mediaSonosAdded => 'Sonos ajouté';

  @override
  String get mediaSonosNoRooms => 'L\'enceinte n\'a signalé aucune pièce.';

  @override
  String get mediaSonosNoAddress => 'aucune adresse';

  @override
  String mediaSonosUnreachable(String host) {
    return 'Aucun Sonos n\'a répondu à $host.';
  }

  @override
  String get settingsMenuHomeAssistant => 'Home Assistant';

  @override
  String get settingsMenuHomeAssistantSummary =>
      'Connexion, tableau de bord, mode kiosque';

  @override
  String get settingsMenuVoiceSatellite => 'Voice Satellite';

  @override
  String get settingsMenuVoiceSatelliteSummary =>
      'Mot de réveil, écoute en arrière-plan';

  @override
  String get settingsMenuEsphome => 'ESPHome';

  @override
  String get settingsMenuEsphomeSummary => 'Entités natives et proxy Bluetooth';

  @override
  String get settingsMenuScreenAudio => 'Écran et audio';

  @override
  String get settingsMenuScreenAudioSummary => 'Luminosité, volume, microphone';

  @override
  String get settingsMenuScreensaver => 'Économiseur d\'écran';

  @override
  String get settingsMenuScreensaverSummary =>
      'Délai d\'inactivité, modes, réveil au mouvement';

  @override
  String get settingsMenuBrowser => 'Navigation web';

  @override
  String get settingsMenuBrowserSummary => 'Cache, SSL, niveau de zoom';

  @override
  String get settingsMenuMediaPlayer => 'Lecteur multimédia';

  @override
  String get settingsMenuMediaPlayerSummary =>
      'Music Assistant, Sendspin, Sonos';

  @override
  String get settingsMenuDlna => 'Récepteur DLNA';

  @override
  String get settingsMenuDlnaSummary =>
      'Lire des images, vidéos et fichiers audio à distance';

  @override
  String get settingsMenuIntercom => 'Interphone';

  @override
  String get settingsMenuIntercomSummary => 'Communiquer entre kiosques';

  @override
  String get settingsMenuCamera => 'Caméra';

  @override
  String get settingsMenuCameraSummary =>
      'Caméra de l\'appareil, mouvement, diffusion';

  @override
  String get settingsMenuCameraStreams => 'Flux de caméras';

  @override
  String get settingsMenuCameraStreamsSummary =>
      'Caméras Go2RTC et Home Assistant';

  @override
  String get settingsMenuKiosk => 'Mode kiosque';

  @override
  String get settingsMenuKioskSummary =>
      'Geste de sortie, code PIN, boutons matériels';

  @override
  String get settingsMenuHomeLauncher => 'Lanceur d\'accueil';

  @override
  String get settingsMenuHomeLauncherSummary =>
      'Remplacer l\'écran d\'accueil de l\'appareil';

  @override
  String get settingsMenuAppLauncher => 'Lanceur d\'applications';

  @override
  String get settingsMenuAppLauncherSummary =>
      'Ouvrir d\'autres applications depuis le kiosque';

  @override
  String get settingsMenuGestures => 'Gestes';

  @override
  String get settingsMenuGesturesSummary =>
      'Gestes tactiles, de la main et par claquements';

  @override
  String get settingsMenuDevice => 'Appareil';

  @override
  String get settingsMenuDeviceSummary =>
      'Nom, thème de l\'application, accès à distance';

  @override
  String get settingsMenuFleet => 'Gestion de flotte';

  @override
  String get settingsMenuFleetSummary => 'Diriger ou suivre d\'autres kiosques';

  @override
  String get settingsMenuPlugins => 'Gestionnaire de plugins';

  @override
  String get settingsMenuPluginsSummary => 'Installer et gérer des plugins';

  @override
  String get settingsMenuLogs => 'Journaux';

  @override
  String get settingsMenuLogsSummary =>
      'Journal de l\'application et console web';

  @override
  String get settingsMenuAbout => 'À propos';

  @override
  String get settingsMenuAboutSummary => 'Version, auteur, licence';

  @override
  String get settingsMenuOverview => 'Vue d\'ensemble';

  @override
  String get settingsMenuOverviewSummary => 'Écran et contrôles rapides';

  @override
  String get settingsMenuLockdown => 'Mode verrouillage';

  @override
  String get settingsMenuLockdownSummary =>
      'Désactiver les interactions à l\'écran';

  @override
  String get settingsMenuFiles => 'Gestionnaire de fichiers';

  @override
  String get settingsMenuFilesSummary =>
      'Parcourir, télécharger et envoyer des fichiers';

  @override
  String get settingsGroupHomeAssistant => 'Home Assistant';

  @override
  String get settingsGroupDisplay => 'Affichage';

  @override
  String get settingsGroupMediaCameras => 'Média et caméras';

  @override
  String get settingsGroupHousehold => 'Foyer';

  @override
  String get settingsGroupKiosk => 'Kiosque';

  @override
  String get settingsGroupSystem => 'Système';

  @override
  String get settingsMenuMenu => 'Menu';

  @override
  String get settingsMenuTheme => 'Thème';

  @override
  String get settingsMenuLogout => 'Se déconnecter';

  @override
  String get settingsMenuSwitchKiosk => 'Changer de kiosque';

  @override
  String settingsMenuThemeState(String theme) {
    return 'Thème : $theme';
  }

  @override
  String get settingsMenuThemeAuto => 'Automatique';

  @override
  String get settingsMenuOverviewHeadlessSummary => 'État et commandes rapides';

  @override
  String get settingsMenuHomeAssistantHeadlessSummary => 'Connexion';

  @override
  String get settingsMenuAudio => 'Audio';

  @override
  String get settingsMenuAudioSummary => 'Volume, micro';

  @override
  String get settingsGroupMedia => 'Médias';

  @override
  String get settingsMenuDlnaHeadlessSummary => 'Lire de l\'audio à distance';

  @override
  String get settingsMenuGesturesHeadlessSummary =>
      'Gestes par bouton et claquements';

  @override
  String get settingsMenuLeds => 'Contrôle des LED';

  @override
  String get settingsMenuLedsSummary =>
      'Couleurs et effets des voyants d\'état';

  @override
  String get settingsLedTimers => 'Minuteurs';

  @override
  String get settingsLedNotifications => 'Notifications';

  @override
  String get settingsLedIdle => 'Au repos';

  @override
  String get settingsLedEffects => 'Effets';

  @override
  String get settingsGroupKioskSatellite => 'Kiosk Satellite';

  @override
  String get settingsMenuNavigation => 'Navigation';

  @override
  String get settingsMenuNavigationSummary => 'Classique ou Compass';

  @override
  String get navigationStyleSection => 'Style de navigation';

  @override
  String get navigationLayoutSection => 'Disposition de Compass';

  @override
  String get navigationOptionsSection => 'Options de Compass';

  @override
  String get settingNavStyleTitle => 'Style de navigation';

  @override
  String get settingNavStyleDescription =>
      'Classique garde le menu latéral, l\'actualisation par glissement et le carrousel de tableau de bord. Compass passe d\'une vue à l\'autre par glissement, les vues étant disposées en croix.';

  @override
  String get settingNavCompassLayoutTitle => 'Disposition de Compass';

  @override
  String get settingNavCompassLayoutViewsDescription =>
      'Jusqu\'à deux vues de chaque côté. Ajoutez plusieurs vues de tableaux de bord Home Assistant et une seule de chaque autre type.';

  @override
  String get settingNavCompassAnimationTitle => 'Animation de balayage';

  @override
  String get settingNavCompassAnimationDescription =>
      'Dézoomer pour montrer les vues autour, ou glisser directement.';

  @override
  String get settingNavCompassPositionTitle =>
      'Afficher la position pendant le balayage';

  @override
  String get settingNavCompassPositionDescription =>
      'Une petite carte de l\'endroit où vous êtes.';

  @override
  String get settingNavCompassReturnMinutesTitle => 'Revenir au centre';

  @override
  String get settingNavCompassReturnMinutesDescription =>
      'Revenir à la vue centrale après ce délai sans toucher l\'écran. Mettez 0 pour rester sur la vue.';

  @override
  String get settingNavCompassMenuItemsTitle => 'Éléments du menu';

  @override
  String get settingNavQuickControlsItemsDescription =>
      'Ce qu\'affiche la vue Commandes rapides. Partagé avec le menu latéral.';

  @override
  String get navigationClassic => 'Classique';

  @override
  String get navigationCompass => 'Compass';

  @override
  String get navigationZoom => 'Zoom';

  @override
  String get navigationSlide => 'Glisser';

  @override
  String get compassClassicViewHint => 'Vue Home Assistant avec menu latéral.';

  @override
  String get compassCompassHint => 'Glissez entre des vues disposées en croix.';

  @override
  String get compassLayoutViewsHint =>
      'Jusqu\'à deux vues de chaque côté. Ajoutez plusieurs vues de tableaux de bord Home Assistant et une seule de chaque autre type. Touchez une vue pour la modifier, y compris celle du centre.';

  @override
  String get compassOffNote =>
      'L\'actualisation par glissement, le carrousel de tableau de bord et le glissement depuis le bord qui ouvre le menu latéral sont désactivés tant que Compass est actif.';

  @override
  String get settingOffUnderCompass =>
      'Désactivé tant que la navigation Compass est active.';

  @override
  String get compassQuickControlsView => 'Commandes rapides';

  @override
  String get compassHomeDashboard => 'Home Assistant';

  @override
  String get compassAppLauncher => 'Lanceur d\'applications';

  @override
  String get compassCenter => 'Centre';

  @override
  String get compassAddTile => 'Ajouter';

  @override
  String get compassAddView => 'Ajouter une vue';

  @override
  String get compassMoveIn => 'Rapprocher';

  @override
  String get compassMoveOut => 'Éloigner';

  @override
  String get compassReplace => 'Remplacer';

  @override
  String get compassRemove => 'Retirer';

  @override
  String get compassChange => 'Modifier';

  @override
  String get compassSideUp => 'Haut';

  @override
  String get compassSideRight => 'Droite';

  @override
  String get compassSideDown => 'Bas';

  @override
  String get compassSideLeft => 'Gauche';

  @override
  String compassFirstView(String side) {
    return '$side, première vue';
  }

  @override
  String compassSecondView(String side) {
    return '$side, deuxième vue';
  }

  @override
  String get compassAddAbove => 'Ajouter une vue en haut';

  @override
  String get compassAddBelow => 'Ajouter une vue en bas';

  @override
  String get compassAddLeft => 'Ajouter une vue à gauche';

  @override
  String get compassAddRight => 'Ajouter une vue à droite';

  @override
  String get compassChangeCenter => 'Modifier la vue centrale';

  @override
  String compassReplaceTitle(String name) {
    return 'Remplacer $name';
  }

  @override
  String get compassKindDashboard => 'Tableau de bord Home Assistant';

  @override
  String get compassKindDashboardHint =>
      'N\'importe quelle vue, pages personnalisées et pages d\'applications';

  @override
  String get compassKindTaken => 'Déjà placée';

  @override
  String get compassKindUnavailable => 'Non configuré sur ce kiosque';

  @override
  String get compassKioskLocked => 'Kiosque verrouillé';

  @override
  String get compassQuickControls => 'Commandes rapides';

  @override
  String get compassOpen => 'Ouvrir';

  @override
  String get compassStateOn => 'Activé';

  @override
  String get compassStateOff => 'Désactivé';

  @override
  String get compassHoldMode => 'Mode maintien';

  @override
  String get settingsMenuGroundControl => 'Ground Control';

  @override
  String get settingsMenuGroundControlFeatures => 'Voice Match et Vision Match';

  @override
  String get settingsMenuNativeDashboards => 'Tableaux de bord natifs';

  @override
  String get settingNativeDashboardsHapticsDescription =>
      'Vibrer lors de l\'utilisation des boutons, curseurs et cadrans des tableaux de bord natifs. Nécessite un moteur de vibration.';

  @override
  String get settingNativeDashboardsThemeDescription =>
      'L\'apparence et les sons des tableaux de bord natifs.';

  @override
  String get nativeDashboardsThemeDefault => 'Par défaut';

  @override
  String get nativeDashboardsThemeHint =>
      'Apparence, vibrations et sons d\'appui';

  @override
  String get nativeDashboardsThemeGlass => 'Verre';

  @override
  String get settingNativeDashboardsBackgroundColorDescription =>
      'La couleur derrière les cartes.';

  @override
  String get settingNativeDashboardsBackgroundImageTitle => 'Image de fond';

  @override
  String get settingNativeDashboardsBackgroundImageDescription =>
      'Une photo de la galerie de l\'appareil.';

  @override
  String get nativeDashboardsBackgroundImage => 'Image';

  @override
  String get settingNativeDashboardsBackgroundUrlDescription =>
      'L\'adresse d\'une image que l\'appareil télécharge.';

  @override
  String get settingNativeDashboardsBackgroundRefreshTitle =>
      'Actualiser l\'image';

  @override
  String get settingNativeDashboardsBackgroundRefreshDescription =>
      'Minutes entre deux récupérations de l\'image. 0 ne la récupère qu\'à l\'enregistrement de l\'adresse.';

  @override
  String get nativeDashboardsNew => 'Nouveau tableau de bord';

  @override
  String get nativeDashboardsEmptyTitle =>
      'Aucun tableau de bord natif pour l\'instant';

  @override
  String get nativeDashboardsEmptyText =>
      'Les tableaux de bord natifs sont dessinés sans navigateur : ils s\'ouvrent plus vite et utilisent moins de mémoire qu\'un tableau de bord Home Assistant.';

  @override
  String get nativeDashboardsCreate => 'Créer';

  @override
  String get nativeDashboardsCopyLink => 'Copier le lien';

  @override
  String get nativeDashboardsLinkCopied => 'Lien copié';

  @override
  String get nativeDashboardsReplaceFromFile => 'Remplacer depuis un fichier';

  @override
  String nativeDashboardsReplaceTitle(String name) {
    return 'Remplacer $name ?';
  }

  @override
  String get nativeDashboardsReplaceText =>
      'Les vues, cartes et docks du fichier remplacent ceux de ce tableau de bord. Son nom et son lien restent, il garde donc sa place de tableau de bord de démarrage, dans la rotation des vues et dans Compass.';

  @override
  String get nativeDashboardsReplace => 'Remplacer';

  @override
  String get nativeDashboardsReplaced => 'Tableau de bord remplacé';

  @override
  String nativeDashboardsDeleteTitle(String name) {
    return 'Supprimer $name ?';
  }

  @override
  String get nativeDashboardsDeleteText =>
      'Les liens qui l\'ouvrent ne fonctionneront plus.';

  @override
  String get nativeDashboardsThemeNotebook => 'Cahier';

  @override
  String get nativeDashboardsThemeWood => 'Bois';

  @override
  String get nativeDashboardsRedo => 'Rétablir';

  @override
  String get nativeDashboardsAddCard => 'Ajouter une carte';

  @override
  String get nativeDashboardsCover => 'Volet';

  @override
  String get nativeDashboardsCoverHint =>
      'Un volet avec ses boutons et ses curseurs';

  @override
  String get nativeDashboardsControls => 'Commandes';

  @override
  String get nativeDashboardsCoverButtons => 'Boutons';

  @override
  String get nativeDashboardsCoverPosition => 'Curseur de position';

  @override
  String get nativeDashboardsCoverTilt => 'Curseur d\'inclinaison';

  @override
  String get nativeDashboardsViewOrder => 'Ordre des vues';

  @override
  String get nativeDashboardsMargins => 'Marges';

  @override
  String get nativeDashboardsMarginTop => 'Haut';

  @override
  String get nativeDashboardsMarginLeft => 'Gauche';

  @override
  String get nativeDashboardsGraphExtrema => 'Min. et max.';

  @override
  String get nativeDashboardsGraphAverageShown => 'Moyenne';

  @override
  String get nativeDashboardsGraphValueLabels => 'Étiquettes de valeurs';

  @override
  String get nativeDashboardsGraphTimeLabels => 'Étiquettes d\'heure';

  @override
  String get nativeDashboardsLineColor => 'Couleur de la ligne';

  @override
  String get nativeDashboardsColorThresholds => 'Couleurs selon la valeur';

  @override
  String get nativeDashboardsAddColor => 'Ajouter une couleur';

  @override
  String get nativeDashboardsColorRules => 'Couleurs selon l\'état';

  @override
  String get nativeDashboardsColorRulesHint =>
      'La première couleur dont les conditions sont remplies s\'affiche.';

  @override
  String get nativeDashboardsCardEntity => 'L\'entité de la carte';

  @override
  String get nativeDashboardsEachEntity => 'Chaque entité de la carte';

  @override
  String get nativeDashboardsPointsPerHour => 'Points par heure';

  @override
  String get nativeDashboardsPointValue => 'Chaque point montre';

  @override
  String get nativeDashboardsPointHighest => 'Plus haut';

  @override
  String get nativeDashboardsPointLowest => 'Plus bas';

  @override
  String get nativeDashboardsPointFirst => 'Premier';

  @override
  String get nativeDashboardsPointLast => 'Dernier';

  @override
  String get nativeDashboardsStateSize => 'Taille de la valeur';

  @override
  String get nativeDashboardsAspectRatio => 'Format d\'image';

  @override
  String get nativeDashboardsIconSize => 'Taille des icônes';

  @override
  String get nativeDashboardsStack => 'Pile';

  @override
  String get nativeDashboardsStackHint =>
      'Des cartes les unes sous les autres ou côte à côte, réunies en une seule carte.';

  @override
  String get nativeDashboardsStackFrame => 'Afficher comme une seule carte';

  @override
  String get nativeDashboardsStackCards => 'Cartes';

  @override
  String get nativeDashboardsGauge => 'Jauge';

  @override
  String get nativeDashboardsMap => 'Carte';

  @override
  String get nativeDashboardsMapHint =>
      'Personnes, traceurs et zones sur un plan des rues.';

  @override
  String get nativeDashboardsMapStyle => 'Style de carte';

  @override
  String get nativeDashboardsMapTileUrl => 'URL des tuiles';

  @override
  String get nativeDashboardsMapGray => 'Gris';

  @override
  String get nativeDashboardsMapMuted => 'Atténué';

  @override
  String get nativeDashboardsMapMarkers => 'Marqueurs';

  @override
  String get nativeDashboardsMapPin => 'Épingle';

  @override
  String get nativeDashboardsMapDot => 'Point';

  @override
  String get nativeDashboardsMapAccuracy => 'Précision GPS';

  @override
  String get nativeDashboardsMapDefaultZoom => 'Zoom par défaut';

  @override
  String get nativeDashboardsMapFollow => 'Suivre les entités';

  @override
  String get nativeDashboardsMapFitZones => 'Ajuster aux zones';

  @override
  String get nativeDashboardsMapPanZoom => 'Déplacer et zoomer';

  @override
  String get nativeDashboardsMapRecenter => 'Recentrer';

  @override
  String get nativeDashboardsGaugeHint =>
      'La valeur d\'un capteur sur un cadran ou une barre.';

  @override
  String get nativeDashboardsGaugeClassic => 'Classique';

  @override
  String get nativeDashboardsGaugeRing => 'Anneau';

  @override
  String get nativeDashboardsGaugeBar => 'Barre';

  @override
  String get nativeDashboardsGaugeNeedle => 'Aiguille';

  @override
  String get nativeDashboardsUnit => 'Unité';

  @override
  String get nativeDashboardsSeparator => 'Séparateur';

  @override
  String get nativeDashboardsSeparatorHint =>
      'Une ligne, une ligne avec un titre ou un espace vide entre les cartes.';

  @override
  String get nativeDashboardsPill => 'Pilule';

  @override
  String get nativeDashboardsPillHint =>
      'Un bouton arrondi qui allume et éteint ou glisse pour régler un niveau, avec des sous-boutons.';

  @override
  String get nativeDashboardsPopup => 'Fenêtre contextuelle';

  @override
  String get nativeDashboardsPopupHint =>
      'Des cartes dans un panneau qui glisse vers le haut quand un bouton ou un lien l\'ouvre.';

  @override
  String get nativeDashboardsSeparatorLine => 'Ligne';

  @override
  String get nativeDashboardsSeparatorSpace => 'Espace';

  @override
  String get nativeDashboardsLineStyle => 'Style de ligne';

  @override
  String get nativeDashboardsLineSolid => 'Continue';

  @override
  String get nativeDashboardsLineDashed => 'Tirets';

  @override
  String get nativeDashboardsLineDotted => 'Pointillés';

  @override
  String get nativeDashboardsThickness => 'Épaisseur';

  @override
  String get nativeDashboardsSpacing => 'Espacement';

  @override
  String get nativeDashboardsPillSwitch => 'Interrupteur';

  @override
  String get nativeDashboardsPillSlider => 'Curseur';

  @override
  String get nativeDashboardsSlideToOff => 'Glisser pour éteindre';

  @override
  String get nativeDashboardsSubButtons => 'Sous-boutons';

  @override
  String get nativeDashboardsCloseAfter => 'Fermer après';

  @override
  String get nativeDashboardsSwipe => 'Balayage';

  @override
  String get nativeDashboardsSwipeHint =>
      'Plusieurs cartes au même endroit, parcourues une à une d\'un balayage.';

  @override
  String get nativeDashboardsTabs => 'Onglets';

  @override
  String get nativeDashboardsTabsHint =>
      'Des cartes sous une rangée d\'onglets, un onglet à la fois.';

  @override
  String get nativeDashboardsAutoAdvance => 'Défilement automatique';

  @override
  String get nativeDashboardsPageDots => 'Points de page';

  @override
  String get nativeDashboardsLoopPages => 'Pages en boucle';

  @override
  String get nativeDashboardsDefaultTab => 'Onglet par défaut';

  @override
  String get nativeDashboardsTab => 'Onglet';

  @override
  String get nativeDashboardsGraphMin => 'Min';

  @override
  String get nativeDashboardsGraphAverage => 'Moy';

  @override
  String get nativeDashboardsGraphMax => 'Max';

  @override
  String get nativeDashboardsFeaturesPosition => 'Position des fonctionnalités';

  @override
  String get nativeDashboardsFeaturesInline => 'En ligne';

  @override
  String get nativeDashboardsMarginBottom => 'Bas';

  @override
  String get nativeDashboardsMarginRight => 'Droite';

  @override
  String get nativeDashboardsVisibilityHint =>
      'Affiché lorsque toutes les conditions sont remplies.';

  @override
  String get nativeDashboardsAddCondition => 'Ajouter une condition';

  @override
  String get nativeDashboardsConditionState => 'État de l\'entité';

  @override
  String get nativeDashboardsConditionNumericState => 'État numérique';

  @override
  String get nativeDashboardsConditionScreen => 'Taille d\'écran';

  @override
  String get nativeDashboardsConditionPerson => 'Personne au kiosque';

  @override
  String get nativeDashboardsConditionKiosk => 'Kiosque';

  @override
  String get nativeDashboardsConditionKioskState => 'État du kiosque';

  @override
  String get nativeDashboardsConditionAnd => 'Toutes';

  @override
  String get nativeDashboardsConditionOr => 'Au moins une';

  @override
  String get nativeDashboardsStateIs => 'Est';

  @override
  String get nativeDashboardsStateIsNot => 'N\'est pas';

  @override
  String get nativeDashboardsOtherState => 'Autre état';

  @override
  String get nativeDashboardsAbove => 'Au-dessus de';

  @override
  String get nativeDashboardsBelow => 'En dessous de';

  @override
  String get nativeDashboardsScreenMobile => 'Mobile';

  @override
  String get nativeDashboardsScreenTablet => 'Tablette';

  @override
  String get nativeDashboardsScreenDesktop => 'Ordinateur';

  @override
  String get nativeDashboardsScreenWide => 'Large';

  @override
  String get nativeDashboardsAfter => 'Après';

  @override
  String get nativeDashboardsBefore => 'Avant';

  @override
  String get nativeDashboardsDays => 'Jours';

  @override
  String get nativeDashboardsTimerRunning => 'Minuteur en cours';

  @override
  String get nativeDashboardsAlarmRinging => 'Alarme qui sonne';

  @override
  String get nativeDashboardsHaUnreachable => 'Home Assistant injoignable';

  @override
  String get nativeDashboardsHiddenNow => 'Masqué maintenant';

  @override
  String get nativeDashboardsPreviewAs => 'Aperçu en tant que';

  @override
  String get nativeDashboardsAsItIs => 'Tel quel';

  @override
  String get nativeDashboardsNobody => 'Personne';

  @override
  String get nativeDashboardsDay => 'Jour';

  @override
  String get nativeDashboardsRemoveSectionTitle => 'Retirer cette section ?';

  @override
  String get nativeDashboardsRemoveSectionMessage =>
      'Ses cartes sont retirées avec elle. Annuler les rétablit jusqu\'à ce que vous touchiez Terminé.';

  @override
  String get nativeDashboardsRemoveViewTitle => 'Retirer cette vue ?';

  @override
  String get nativeDashboardsRemoveViewMessage =>
      'Ses sections et ses cartes sont retirées avec elle. Annuler les rétablit jusqu\'à ce que vous touchiez Terminé.';

  @override
  String get nativeDashboardsEditOnKiosk => 'Modifier sur le kiosque';

  @override
  String get nativeDashboardsHeight => 'Hauteur';

  @override
  String get nativeDashboardsPreviewFailed =>
      'Le kiosque n\'a pas pu dessiner cette vue.';

  @override
  String get nativeDashboardsInformation => 'Informations';

  @override
  String get nativeDashboardsSearchCards => 'Rechercher des cartes';

  @override
  String get nativeDashboardsShowCurrentWeather => 'Afficher la météo actuelle';

  @override
  String get nativeDashboardsCardSettings => 'Réglages de la carte';

  @override
  String get nativeDashboardsAddSection => 'Ajouter une section';

  @override
  String get nativeDashboardsSectionSettings => 'Réglages de la section';

  @override
  String get nativeDashboardsSectionWidthHint =>
      'Nombre de colonnes de la vue occupées par la section quand l\'écran a la place.';

  @override
  String get nativeDashboardsHeadingStyle => 'Style';

  @override
  String get nativeDashboardsHeadingStyleTitle => 'Titre';

  @override
  String get nativeDashboardsHeadingStyleSubtitle => 'Sous-titre';

  @override
  String get nativeDashboardsAlignment => 'Alignement';

  @override
  String get nativeDashboardsAlignLeft => 'Gauche';

  @override
  String get nativeDashboardsAlignCenter => 'Centre';

  @override
  String get nativeDashboardsAlignRight => 'Droite';

  @override
  String get nativeDashboardsViewSettings => 'Réglages de la vue';

  @override
  String get nativeDashboardsMaxSections =>
      'Nombre maximal de sections en largeur';

  @override
  String get nativeDashboardsIconColor => 'Couleur de l\'icône';

  @override
  String get nativeDashboardsIconColorsWhenOff =>
      'Couleurs des icônes à l\'arrêt';

  @override
  String get nativeDashboardsColumnWidths => 'Largeurs des colonnes';

  @override
  String nativeDashboardsColumnNumber(String number) {
    return 'Colonne $number';
  }

  @override
  String get nativeDashboardsEqualWidths => 'Largeurs égales';

  @override
  String get nativeDashboardsHeader => 'En-tête';

  @override
  String get nativeDashboardsFooter => 'Pied de page';

  @override
  String get nativeDashboardsMiniGraph => 'Mini graphique';

  @override
  String get nativeDashboardsMiniGraphHint =>
      'Capteurs et leur historique en courbes';

  @override
  String get nativeDashboardsClockWeather => 'Horloge et météo';

  @override
  String get nativeDashboardsClockWeatherHint =>
      'L\'heure, la météo actuelle et les jours suivants';

  @override
  String get nativeDashboardsHoursToShow => 'Heures à afficher';

  @override
  String get nativeDashboardsForecastDays => 'Jours de prévision';

  @override
  String get nativeDashboardsLayout => 'Disposition';

  @override
  String get nativeDashboardsVertical => 'Verticale';

  @override
  String get nativeDashboardsHorizontal => 'Horizontale';

  @override
  String get nativeDashboardsSecondaryInfo => 'Information secondaire';

  @override
  String get nativeDashboardsInfoState => 'État';

  @override
  String get nativeDashboardsInfoLastChanged => 'Dernier changement';

  @override
  String get nativeDashboardsShowEntityPicture =>
      'Afficher l\'image de l\'entité';

  @override
  String get nativeDashboardsShowState => 'Afficher l\'état';

  @override
  String get nativeDashboardsShowName => 'Afficher le nom';

  @override
  String get nativeDashboardsGraphHeight => 'Hauteur du graphique';

  @override
  String get nativeDashboardsLineWidth => 'Épaisseur de ligne';

  @override
  String get nativeDashboardsDecimals => 'Décimales';

  @override
  String get nativeDashboardsAuto => 'Auto';

  @override
  String get nativeDashboardsShow => 'Afficher';

  @override
  String get nativeDashboardsLegend => 'Légende';

  @override
  String get nativeDashboardsFill => 'Remplissage';

  @override
  String get nativeDashboardsSmoothing => 'Lissage';

  @override
  String get nativeDashboardsTemperatureSensor => 'Capteur de température';

  @override
  String get nativeDashboardsCamera => 'Caméra';

  @override
  String get nativeDashboardsCameraHint =>
      'L\'image ou la vidéo en direct d\'une caméra';

  @override
  String get nativeDashboardsLiveVideo => 'Vidéo en direct';

  @override
  String get nativeDashboardsFit => 'Ajustement';

  @override
  String get nativeDashboardsFitCover => 'Couvrir';

  @override
  String get nativeDashboardsFitContain => 'Contenir';

  @override
  String get nativeDashboardsFitFill => 'Remplir';

  @override
  String get nativeDashboardsGraph => 'Graphique';

  @override
  String get nativeDashboardsFromEntity => 'De l\'entité';

  @override
  String get nativeDashboardsHeading => 'Titre';

  @override
  String get nativeDashboardsAddEntity => 'Ajouter une entité';

  @override
  String get nativeDashboardsSize => 'Taille';

  @override
  String get nativeDashboardsWidth => 'Largeur';

  @override
  String get nativeDashboardsRows => 'Lignes';

  @override
  String get nativeDashboardsTap => 'Appui';

  @override
  String get nativeDashboardsMoreInfo => 'Plus d\'infos';

  @override
  String get nativeDashboardsCustomAction => 'Action personnalisée';

  @override
  String get nativeDashboardsTile => 'Tuile';

  @override
  String get nativeDashboardsLightCard => 'Lumière';

  @override
  String get nativeDashboardsThermostat => 'Thermostat';

  @override
  String get nativeDashboardsTileHint =>
      'N\'importe quelle entité, avec des fonctionnalités comme la luminosité ou les boutons de volet.';

  @override
  String get nativeDashboardsLightHint =>
      'Une commande de luminosité ronde pour une lumière.';

  @override
  String get nativeDashboardsThermostatHint =>
      'Un cadran pour une entité de climatisation.';

  @override
  String get nativeDashboardsButtonHint => 'Lance une action d\'un seul appui.';

  @override
  String get nativeDashboardsEntitiesHint =>
      'Une liste d\'entités, une par ligne.';

  @override
  String get nativeDashboardsSensorHint => 'La valeur d\'un capteur.';

  @override
  String get nativeDashboardsHeadingHint => 'Un titre pour une section.';

  @override
  String get nativeDashboardsLightBrightness => 'Luminosité';

  @override
  String get nativeDashboardsCoverOpenClose => 'Ouvrir et fermer le volet';

  @override
  String get nativeDashboardsSelectOptions => 'Options de sélection';

  @override
  String get nativeDashboardsFanSpeed => 'Vitesse du ventilateur';

  @override
  String get nativeDashboardsFeatureLightColorTemp => 'Température de couleur';

  @override
  String get nativeDashboardsFeatureCoverPosition => 'Position du volet';

  @override
  String get nativeDashboardsFeatureToggle => 'Basculer';

  @override
  String get nativeDashboardsFeatureTargetTemperature => 'Température cible';

  @override
  String get nativeDashboardsFeatureLockCommands => 'Commandes de la serrure';

  @override
  String get nativeDashboardsFeatureAlarmModes => 'Modes d\'alarme';

  @override
  String get nativeDashboardsFeatureNumericInput => 'Saisie numérique';

  @override
  String get nativeDashboardsFeatureVolumeSlider =>
      'Curseur de volume du lecteur multimédia';

  @override
  String get nativeDashboardsEnterCode => 'Saisir le code';

  @override
  String get nativeDashboardsHvacModes => 'Modes CVC';

  @override
  String get nativeDashboardsEmptyView =>
      'Cette vue n\'a pas encore de cartes.';

  @override
  String get nativeDashboardsAddDock => 'Ajouter un dock';

  @override
  String get nativeDashboardsDock => 'Dock';

  @override
  String get nativeDashboardsDockSettings => 'Réglages du dock';

  @override
  String get nativeDashboardsDockEdge => 'Bord';

  @override
  String get nativeDashboardsDockOrderHint =>
      'Les docks sont disposés dans l\'ordre. Le premier occupe toute la longueur de son bord et les suivants se placent dans l\'espace restant. Sur les téléphones, les docks de gauche et de droite passent en bas.';

  @override
  String get nativeDashboardsMoveEarlier => 'Placer avant';

  @override
  String get nativeDashboardsMoveLater => 'Placer après';

  @override
  String get nativeDashboardsRemoveDockTitle => 'Retirer ce dock ?';

  @override
  String get nativeDashboardsRemoveDockMessage =>
      'Ses cartes sont retirées avec lui. Annuler les rétablit jusqu\'à ce que vous touchiez Terminé.';

  @override
  String get nativeDashboardsNavigationHint =>
      'Des boutons pour les vues du tableau de bord, conçus pour les docks.';

  @override
  String get nativeDashboardsDockFloating => 'Flottant';

  @override
  String get nativeDashboardsDockFlat => 'Plat';

  @override
  String get nativeDashboardsAddButton => 'Ajouter un bouton';

  @override
  String get nativeDashboardsEditButton => 'Modifier le bouton';

  @override
  String get nativeDashboardsGoTo => 'Aller à';

  @override
  String get nativeDashboardsLink => 'Lien';

  @override
  String get nativeDashboardsUseViews => 'Utiliser les vues du tableau de bord';

  @override
  String get nativeDashboardsFoldedDocks => 'Docks qui ne tiennent pas';

  @override
  String get nativeDashboardsGlance => 'Coup d\'œil';

  @override
  String get nativeDashboardsGlanceHint =>
      'Plusieurs entités côte à côte, avec leurs icônes et leurs états.';

  @override
  String get nativeDashboardsPicture => 'Image';

  @override
  String get nativeDashboardsPictureHint =>
      'Une image d\'un lien ou de Home Assistant, avec une action à l\'appui.';

  @override
  String get nativeDashboardsBadges => 'Badges';

  @override
  String get nativeDashboardsBadgesHint =>
      'Petites pastilles avec l\'icône et l\'état d\'entités, conçues pour un en-tête.';

  @override
  String get nativeDashboardsBadge => 'Badge';

  @override
  String get nativeDashboardsColumns => 'Colonnes';

  @override
  String get nativeDashboardsFromTemplate => 'Partir d\'un modèle';

  @override
  String get nativeDashboardsTemplateScenes => 'Scènes';

  @override
  String get nativeDashboardsNewHint => 'Créer un tableau de bord natif vide.';

  @override
  String get nativeDashboardsLightExtraButton => 'Bouton supplémentaire';

  @override
  String get nativeDashboardsLightExtraIcon => 'Icône du bouton supplémentaire';

  @override
  String get nativeDashboardsPowerButton => 'Bouton marche/arrêt';

  @override
  String get nativeDashboardsColorTempButton =>
      'Bouton de température de couleur';

  @override
  String get nativeDashboardsColorButton => 'Bouton de couleur';

  @override
  String get nativeDashboardsFanModes => 'Modes de ventilation';

  @override
  String get nativeDashboardsSwingModes => 'Modes d\'oscillation';

  @override
  String get nativeDashboardsSwingHorizontalModes =>
      'Modes d\'oscillation horizontale';

  @override
  String get nativeDashboardsPresetModes => 'Préréglages';

  @override
  String get nativeDashboardsCompactStyle => 'Style compact';

  @override
  String get nativeDashboardsDropdown => 'Liste déroulante';

  @override
  String get nativeDashboardsModes => 'Modes';

  @override
  String get nativeDashboardsEditEntity => 'Modifier l\'entité';

  @override
  String get nativeDashboardsViewport => 'Fenêtre d\'affichage';

  @override
  String get nativeDashboardsShowClock => 'Afficher l\'horloge';

  @override
  String get nativeDashboardsShowWeather => 'Afficher la météo';

  @override
  String get nativeDashboardsShowForecast => 'Afficher les prévisions';

  @override
  String get nativeDashboardsDigitalClock => 'Horloge numérique';

  @override
  String get nativeDashboardsDigitalClockHint => 'L\'heure en grands chiffres';

  @override
  String get nativeDashboardsClockSize => 'Taille de l\'horloge';

  @override
  String get nativeDashboardsSmall => 'Petite';

  @override
  String get nativeDashboardsMedium => 'Moyenne';

  @override
  String get nativeDashboardsLarge => 'Grande';

  @override
  String get nativeDashboardsMiniMediaPlayer => 'Mini lecteur multimédia';

  @override
  String get nativeDashboardsMiniMediaPlayerHint =>
      'Ce que lit ce kiosque, avec ses commandes';

  @override
  String get nativeDashboardsTimersHint =>
      'Les minuteurs de ce kiosque, avec des raccourcis pour en lancer un';

  @override
  String get nativeDashboardsCalendarHint =>
      'Les prochains événements de vos calendriers';

  @override
  String get nativeDashboardsCalendarAgenda => 'Agenda';

  @override
  String get nativeDashboardsCalendarWeekStrip => 'Bandeau de la semaine';

  @override
  String get nativeDashboardsCalendarDays => 'Jours à afficher';

  @override
  String get nativeDashboardsCalendarEvents => 'Événements à afficher';

  @override
  String nativeDashboardsCalendarTimeLeft(String duration) {
    return 'Encore $duration';
  }

  @override
  String get nativeDashboardsQuickTimers => 'Minuteurs rapides';

  @override
  String get nativeDashboardsTimerInput => 'Saisie du minuteur';

  @override
  String get nativeDashboardsTimerKeypad => 'Pavé numérique';

  @override
  String nativeDashboardsTimerMinutes(String count) {
    return '$count min';
  }

  @override
  String nativeDashboardsTimerHours(String count) {
    return '$count h';
  }

  @override
  String get nativeDashboardsLibraryButton =>
      'Bouton de la bibliothèque musicale';

  @override
  String get nativeDashboardsFitContent => 'Ajuster au contenu';

  @override
  String get nativeDashboardsPerformAction => 'Effectuer une action';

  @override
  String get nativeDashboardsNavigate => 'Naviguer';

  @override
  String get nativeDashboardsActionData => 'Données (facultatif)';

  @override
  String get nativeDashboardsConfirmAction => 'Demander confirmation';

  @override
  String get nativeDashboardsConfirmQuestion => 'Question';

  @override
  String get nativeDashboardsConfirmOpen => 'Demander avant d\'ouvrir';

  @override
  String get nativeDashboardsConfirmClose => 'Demander avant de fermer';

  @override
  String get nativeDashboardsConfirmDefault => 'Voulez-vous continuer ?';

  @override
  String get nativeDashboardsActionDataInvalid =>
      'Les données doivent être un objet JSON.';

  @override
  String get nativeDashboardsFleetShared =>
      'Partagés avec la flotte. Les modifications sont d\'abord enregistrées sur le leader de la flotte.';

  @override
  String nativeDashboardsFleetUnreachable(String leader) {
    return 'Les tableaux de bord de la flotte ne peuvent pas être modifiés tant que $leader est injoignable.';
  }

  @override
  String get nativeDashboardsFleetChanged =>
      'Ce tableau de bord a été modifié ailleurs pendant que vous le modifiiez. Vos modifications n\'ont pas été enregistrées.';

  @override
  String nativeDashboardsFleetRefused(String leader) {
    return 'Ce kiosque ne peut plus modifier les tableaux de bord de la flotte sur $leader.';
  }

  @override
  String get nativeDashboardsMoveToPrevious => 'Déplacer vers le précédent';

  @override
  String get nativeDashboardsMoveToNext => 'Déplacer vers le suivant';

  @override
  String get nativeDashboardsKioskAction => 'Action Kiosk Satellite';

  @override
  String nativeDashboardsDefaultAction(String action) {
    return 'Par défaut ($action)';
  }

  @override
  String get nativeDashboardsActionRun => 'Exécuter';

  @override
  String get nativeDashboardsActionPress => 'Appuyer';

  @override
  String get nativeDashboardsCardBackground => 'Couleur d\'arrière-plan';

  @override
  String get settingNativeDashboardsUiScaleTitle => 'Échelle de l\'interface';

  @override
  String get settingNativeDashboardsUiScaleDescription =>
      'Taille de tout sur les tableaux de bord natifs.';

  @override
  String get settingNativeDashboardsTextScaleDescription =>
      'Taille du texte sur les tableaux de bord natifs.';

  @override
  String get nativeDashboardsSizing => 'Dimensions';

  @override
  String get compassKindNativeDashboard => 'Tableau de bord natif';

  @override
  String get compassKindNativeDashboardHint =>
      'Autant que la disposition peut en contenir';

  @override
  String get nativeDashboardsCoverOpens => 'S\'ouvre';

  @override
  String get nativeDashboardsOpensLeft => 'Vers la gauche';

  @override
  String get nativeDashboardsOpensRight => 'Vers la droite';

  @override
  String get nativeDashboardsOpensBoth => 'Des deux côtés';

  @override
  String get nativeDashboardsOpensUp => 'Vers le haut';

  @override
  String get nativeDashboardsOpensDown => 'Vers le bas';

  @override
  String get nativeDashboardsCreatedOn => 'Créé sur';

  @override
  String get nativeDashboardsSizeHint =>
      'Les tailles sont en pixels logiques, soit les pixels de l\'écran divisés par son échelle.';

  @override
  String nativeDashboardsSizeThisKiosk(String size, String pixels) {
    return 'Ce kiosque mesure $size ($pixels).';
  }

  @override
  String get nativeDashboardsDiscardTitle => 'Abandonner les modifications ?';

  @override
  String get nativeDashboardsDiscardRevertMessage =>
      'Annule toutes les modifications apportées au tableau de bord pendant cette session de modification.';

  @override
  String get nativeDashboardsDiscard => 'Abandonner';

  @override
  String get nativeDashboardsShowProtocol => 'Afficher le protocole';

  @override
  String get nativeDashboardsSnapshot => 'Instantané';

  @override
  String get nativeDashboardsShowFullScreenButton =>
      'Afficher le bouton plein écran';

  @override
  String get nativeDashboardsFullScreen => 'Plein écran';

  @override
  String get nativeDashboardsDiscardChangedElsewhere =>
      'Abandonner n\'est pas disponible, car ce tableau de bord a aussi été modifié ailleurs pendant cette session de modification.';

  @override
  String get nativeDashboardsShowArtworkBackground =>
      'Afficher la pochette en arrière-plan';

  @override
  String get nativeDashboardsSkin => 'Habillage';

  @override
  String get settingsMenuNativeDashboardsSummary =>
      'Tableaux de bord et interface utilisateur';

  @override
  String get nativeDashboardsUserInterfaceSkinHint =>
      'Habillage, dimensions, vibrations et sons des appuis';

  @override
  String get settingNativeDashboardsTapSoundSkinDescription =>
      'Émettre le son d\'appui de l\'habillage lors de l\'utilisation des boutons, curseurs et cadrans des tableaux de bord natifs.';

  @override
  String get settingNativeDashboardsBackgroundSkinDescription =>
      'Ce qui se trouve derrière les cartes : le fond de l\'habillage, une couleur ou une image.';

  @override
  String get nativeDashboardsMarkdown => 'Markdown';

  @override
  String get nativeDashboardsMarkdownHint =>
      'Du texte en Markdown avec des modèles Home Assistant.';

  @override
  String get nativeDashboardsTemplateCard => 'Modèle';

  @override
  String get nativeDashboardsTemplateCardHint =>
      'Une icône et deux lignes issues de modèles Home Assistant.';

  @override
  String get nativeDashboardsContent => 'Contenu';

  @override
  String get nativeDashboardsPrimaryInfo => 'Information principale';

  @override
  String get nativeDashboardsBadgeIcon => 'Icône du badge';

  @override
  String get nativeDashboardsBadgeColor => 'Couleur du badge';

  @override
  String get nativeDashboardsShowCardBackground =>
      'Afficher le fond de la carte';

  @override
  String get nativeDashboardsWrapSecondaryInfo =>
      'Renvoyer l\'information secondaire à la ligne';

  @override
  String get nativeDashboardsChooseTemplate => 'Choisir un modèle';

  @override
  String nativeDashboardsUseTemplateSkin(String skin) {
    return 'Utiliser l\'habillage $skin ?';
  }

  @override
  String get nativeDashboardsUseTemplateSkinText =>
      'Ce tableau de bord est conçu pour lui. L\'habillage s\'applique à tous les tableaux de bord natifs.';

  @override
  String get nativeDashboardMoreInfoFailed =>
      'Impossible d\'afficher ceci. Touchez pour fermer.';

  @override
  String get nativeDashboardsUseSkin => 'Utiliser l\'habillage';

  @override
  String get nativeDashboardsTemplatesBuiltIn => 'Intégrés';

  @override
  String get nativeDashboardsTemplatesPlugins => 'Plugins';

  @override
  String nativeDashboardsTemplateFromPlugin(String plugin) {
    return 'De $plugin';
  }

  @override
  String get nativeDashboardsTemplateTablet => 'Tablette (1920x1080)';

  @override
  String get nativeDashboardsTemplateTabletHint =>
      'Une vue d\'ensemble avec une caméra, l\'éclairage par pièce et le climat.';

  @override
  String get nativeDashboardsTemplateSmall => 'Petit écran (1280x800)';

  @override
  String get nativeDashboardsTemplateSmallHint =>
      'Moins de cartes, plus grandes, pour un écran de 8 pouces.';

  @override
  String get nativeDashboardsTemplateExtraSmall => 'Très petit écran (960x480)';

  @override
  String get nativeDashboardsTemplateExtraSmallHint =>
      'L\'essentiel en quelques grandes cartes pour un écran de 5 pouces.';

  @override
  String get nativeDashboardsIntro =>
      'Les tableaux de bord natifs sont dessinés directement par Kiosk Satellite, sans WebView entre les deux. Ils s\'ouvrent donc vite et défilent de façon fluide, même sur les appareils plus lents.';

  @override
  String get nativeDashboardsNameStep => 'Nommer le tableau de bord';

  @override
  String get nativeDashboardsAfterCreating =>
      'Après la création du tableau de bord :';

  @override
  String get nativeDashboardsSetDefaultCheck =>
      'Définir comme tableau de bord par défaut';

  @override
  String get nativeDashboardsEditCheck => 'Modifier le tableau de bord';

  @override
  String get nativeDashboardsSetAsDefault => 'Définir par défaut';

  @override
  String nativeDashboardsDefaultSet(String name) {
    return '$name est maintenant le tableau de bord par défaut.';
  }

  @override
  String get nativeDashboardsCompassFull =>
      'Compass n\'a plus de place libre pour le tableau de bord. Retirez d\'abord une vue de sa disposition.';

  @override
  String get nativeDashboardsOpenedTitle => 'Ouvert sur le kiosque';

  @override
  String nativeDashboardsKioskEditing(String name) {
    return '$name est ouvert dans l\'éditeur du kiosque. Touchez d\'abord Terminé ou Abandonner sur le kiosque.';
  }

  @override
  String nativeDashboardsOpenedText(String name) {
    return '$name s\'affiche maintenant sur le kiosque.';
  }

  @override
  String get nativeDashboardsImport => 'Importer depuis un fichier';

  @override
  String get nativeDashboardsExport => 'Exporter en fichier';

  @override
  String get nativeDashboardsExportTitle => 'Inclure les ID d\'entité ?';

  @override
  String get nativeDashboardsExportText =>
      'Incluez-les pour retrouver ce tableau de bord tel quel, sur vos propres kiosques ou depuis une sauvegarde. Laissez-les de côté pour le partager. Chaque carte indique alors seulement le type d\'entité dont elle a besoin, et la personne qui l\'importe la remplit avec sa propre maison. Les noms et titres que vous avez saisis restent dans le fichier dans les deux cas.';

  @override
  String get nativeDashboardsExportInclude => 'Inclure';

  @override
  String get nativeDashboardsExportLeaveOut => 'Laisser de côté';

  @override
  String get nativeDashboardsExported => 'Tableau de bord exporté';

  @override
  String get nativeDashboardsImportTitle =>
      'Utiliser les ID d\'entité du fichier ?';

  @override
  String get nativeDashboardsImportText =>
      'Utilisez-les pour un tableau de bord de cette maison. Choisissez depuis cette maison pour remplir ses cartes avec vos propres entités.';

  @override
  String get nativeDashboardsImportUse => 'Les utiliser';

  @override
  String get nativeDashboardsImportPick => 'Choisir depuis cette maison';

  @override
  String get nativeDashboardsImportBadFile =>
      'Ce fichier n\'est pas un tableau de bord Kiosk Satellite.';

  @override
  String get nativeDashboardsImportNewerFile =>
      'Ce tableau de bord vient d\'une version plus récente de Kiosk Satellite. Mettez l\'application à jour pour l\'importer.';

  @override
  String nativeDashboardsImportMissingPlugins(String plugins) {
    return 'Certaines cartes ont besoin de plugins qui ne sont pas installés : $plugins';
  }

  @override
  String get nativeDashboardsFromTemplateEntitiesHint =>
      'Avec vos entités Home Assistant et adapté à l\'écran.';

  @override
  String get nativeDashboardsImportFileHint =>
      'Téléverser un tableau de bord exporté auparavant.';

  @override
  String get nativeDashboardsDashboardSettings => 'Réglages du tableau de bord';

  @override
  String get nativeDashboardsReturnToView => 'Retour à une vue';

  @override
  String get nativeDashboardsReturnWhenIdle => 'Revenir après une inactivité';

  @override
  String get nativeDashboardsReturnWhenIdleHint =>
      'Revenir à la vue choisie après une période d\'inactivité.';

  @override
  String get nativeDashboardsReturnAfter => 'Revenir après';

  @override
  String get nativeDashboardsCloseButton => 'Bouton de fermeture';

  @override
  String get nativeDashboardsShowCloseButton =>
      'Afficher le bouton de fermeture';

  @override
  String get nativeDashboardsShowCloseButtonHint =>
      'Le X d\'un tableau de bord ouvert par-dessus une autre page. Sans lui, le bouton retour ferme le tableau de bord.';

  @override
  String get nativeDashboardsEntityNames => 'Noms des entités';

  @override
  String get nativeDashboardsShortNames => 'Noms d\'entité courts';

  @override
  String get nativeDashboardsShortNamesHint =>
      'Le nom propre de chaque entité sans celui de son appareil, comme Puissance au lieu de Congélateur Puissance. Une carte qui a son propre nom le garde.';

  @override
  String get nativeDashboardsSkinSameAsSettings => 'Comme dans les paramètres';

  @override
  String get nativeDashboardsVisibility => 'Visibilité';

  @override
  String get nativeDashboardsPopupPosition => 'Position';

  @override
  String get nativeDashboardsPopupPositionDashboard =>
      'Comme le tableau de bord';

  @override
  String get nativeDashboardsEditCode => 'Modifier en code';

  @override
  String get nativeDashboardsCodeDashboard => 'Code du tableau de bord';

  @override
  String get nativeDashboardsCodeView => 'Code de la vue';

  @override
  String get nativeDashboardsCodeCard => 'Code de la carte';

  @override
  String get nativeDashboardsCodeNote =>
      'Les clés peuvent changer d\'une version à l\'autre. Les tableaux de bord enregistrés sont mis à jour automatiquement.';

  @override
  String get nativeDashboardsCodePreview => 'Aperçu';

  @override
  String get nativeDashboardsCodeNoProblems => 'Aucun problème trouvé.';

  @override
  String nativeDashboardsCodeLine(String line) {
    return 'Ligne $line';
  }

  @override
  String get nativeDashboardsCodeDraft =>
      'Aperçu d\'un code qui n\'est pas encore enregistré.';

  @override
  String get nativeDashboardsCodeSaved => 'Code enregistré';

  @override
  String get nativeDashboardsCodeChanged =>
      'Le tableau de bord a été modifié ailleurs. Rechargez le code pour continuer.';

  @override
  String get nativeDashboardsCodeReload => 'Recharger';

  @override
  String get nativeDashboardsCodeDiscardTitle =>
      'Abandonner les modifications du code ?';

  @override
  String get nativeDashboardsCodeDiscardMessage =>
      'Le code que vous avez saisi n\'est pas enregistré.';

  @override
  String get nativeDashboardsCodeTooLarge => 'Le code est trop volumineux.';

  @override
  String get nativeDashboardsCodeTooDeep => 'Trop de niveaux d\'imbrication.';

  @override
  String get nativeDashboardsCodeAlias =>
      'Les ancres et les alias (& et *) ne sont pas pris en charge. Écrivez la partie en entier là où elle est utilisée.';

  @override
  String get nativeDashboardsCodeKeyNotText =>
      'Une clé doit être du texte. Mettez-la entre guillemets.';

  @override
  String get nativeDashboardsCodeBadNumber =>
      'Ce nombre n\'est pas pris en charge.';

  @override
  String nativeDashboardsCodeUnknownKey(String key) {
    return 'Clé inconnue « $key ».';
  }

  @override
  String nativeDashboardsCodeUnknownKeySuggest(String key, String suggestion) {
    return 'Clé inconnue « $key ». Vouliez-vous dire « $suggestion » ?';
  }

  @override
  String nativeDashboardsCodeUnknownCardType(String type) {
    return 'Il n\'existe pas de carte de type « $type ».';
  }

  @override
  String nativeDashboardsCodeCannotHold(String holder, String type) {
    return 'Une carte $holder ne peut pas contenir une carte $type.';
  }

  @override
  String nativeDashboardsCodeExpectText(String key) {
    return '« $key » doit être du texte.';
  }

  @override
  String nativeDashboardsCodeExpectNumber(String key) {
    return '« $key » doit être un nombre.';
  }

  @override
  String nativeDashboardsCodeExpectWhole(String key) {
    return '« $key » doit être un nombre entier.';
  }

  @override
  String nativeDashboardsCodeExpectFlag(String key) {
    return '« $key » doit être true ou false.';
  }

  @override
  String nativeDashboardsCodeExpectList(String key) {
    return '« $key » doit être une liste.';
  }

  @override
  String nativeDashboardsCodeExpectMap(String key) {
    return '« $key » doit être composé de lignes clé: valeur.';
  }

  @override
  String nativeDashboardsCodeWrongValue(String key) {
    return '« $key » a une valeur du mauvais type.';
  }

  @override
  String nativeDashboardsCodeUnknownValue(
    String key,
    String value,
    String values,
  ) {
    return '« $key » n\'accepte pas « $value ». Valeurs acceptées : $values.';
  }

  @override
  String get nativeDashboardsCodeRootNotMap =>
      'Ceci doit être composé de lignes clé: valeur.';

  @override
  String nativeDashboardsCodeEntryNotMap(String key) {
    return 'Chaque élément de « $key » doit être composé de lignes clé: valeur.';
  }

  @override
  String nativeDashboardsCodeReadOnlyKey(String key) {
    return '« $key » est défini par l\'application. Supprimez-le.';
  }

  @override
  String nativeDashboardsCodeBadPath(String key) {
    return '« $key » accepte les lettres minuscules, les chiffres et les tirets.';
  }

  @override
  String nativeDashboardsCodeRepeatedViewPath(String path) {
    return 'Une autre vue a le chemin « $path ».';
  }

  @override
  String nativeDashboardsCodeRetiredKey(String key) {
    return '« $key » n\'est plus utilisé et est ignoré.';
  }

  @override
  String nativeDashboardsCodeDrawFailed(String detail) {
    return 'Le kiosque n\'a pas pu dessiner ceci : $detail';
  }

  @override
  String nativeDashboardsCodeDrawFailedCard(String type, String detail) {
    return 'Le kiosque n\'a pas pu dessiner la carte $type : $detail';
  }

  @override
  String nativeDashboardsCodeUnused(String count) {
    return 'Lignes inutilisées dans ce tableau de bord : $count';
  }

  @override
  String nativeDashboardsCodeEmptyValue(String key) {
    return '« $key » n\'a pas de valeur. Donnez-lui une valeur ou supprimez la ligne.';
  }

  @override
  String nativeDashboardsCodeEmptyEntry(String key) {
    return '« $key » a un élément sans valeur.';
  }

  @override
  String nativeDashboardsCodeOutOfRange(String key, String min, String max) {
    return '« $key » accepte de $min à $max.';
  }

  @override
  String nativeDashboardsCodeTooSmall(String key, String min) {
    return '« $key » doit être au moins $min.';
  }

  @override
  String nativeDashboardsCodeMissingKey(String keys) {
    return 'Il manque $keys.';
  }

  @override
  String nativeDashboardsCodeBadEntity(String value) {
    return '« $value » n\'est pas un ID d\'entité. Un ID d\'entité ressemble à light.kitchen.';
  }

  @override
  String nativeDashboardsCodeUnknownEntity(String value) {
    return 'Home Assistant n\'a pas d\'entité « $value ».';
  }

  @override
  String nativeDashboardsCodeWrongDomain(String type, String domains) {
    return 'Une carte $type accepte une entité de $domains.';
  }

  @override
  String nativeDashboardsCodeBadService(String value) {
    return '« $value » n\'est pas une action de Home Assistant. Une action ressemble à light.turn_on.';
  }

  @override
  String nativeDashboardsCodeBadTime(String key) {
    return '« $key » doit être une heure comme 08:30.';
  }

  @override
  String nativeDashboardsCodeUnknownColor(String value) {
    return '« $value » n\'est pas une couleur connue de l\'application.';
  }

  @override
  String nativeDashboardsCodeBadIcon(String value) {
    return '« $value » n\'est pas un nom d\'icône. Une icône ressemble à mdi:home.';
  }

  @override
  String nativeDashboardsCodeBadMediaQuery(String key) {
    return '« $key » a besoin d\'une partie comme (min-width: 768px).';
  }

  @override
  String nativeDashboardsCodeUnknownView(String path) {
    return 'Aucune vue n\'a le chemin « $path ».';
  }

  @override
  String nativeDashboardsCodeUnknownPopup(String hash) {
    return 'Aucun popup ne s\'ouvre avec « $hash ».';
  }

  @override
  String nativeDashboardsCodeStillUsed(String target) {
    return 'D\'autres parties du tableau de bord mènent à « $target », que ce changement supprime. Modifiez-les d\'abord dans le code du tableau de bord.';
  }

  @override
  String nativeDashboardsCodeLinksStop(String path) {
    return 'Les liens vers la vue « $path » ne fonctionneront plus.';
  }

  @override
  String nativeDashboardsCodeDuplicateId(String id) {
    return 'Une autre partie du tableau de bord a l\'id « $id ».';
  }

  @override
  String nativeDashboardsCodeEarlier(String count) {
    return 'Problèmes déjà présents dans ce tableau de bord : $count';
  }

  @override
  String get nativeDashboardsImageEntity => 'Entité de l\'image';

  @override
  String get nativeDashboardsStatistic => 'Statistique';

  @override
  String get nativeDashboardsStatisticHint =>
      'La moyenne, le minimum, le maximum ou la variation d\'une entité sur une période.';

  @override
  String get nativeDashboardsStatisticChange => 'Variation';

  @override
  String get nativeDashboardsStatisticPeriod => 'Période';

  @override
  String get nativeDashboardsPeriodYesterday => 'Hier';

  @override
  String get nativeDashboardsPeriodThisWeek => 'Cette semaine';

  @override
  String get nativeDashboardsPeriodLastWeek => 'Semaine dernière';

  @override
  String get nativeDashboardsPeriodThisMonth => 'Ce mois-ci';

  @override
  String get nativeDashboardsPeriodLastMonth => 'Mois dernier';

  @override
  String get nativeDashboardsPeriodThisYear => 'Cette année';

  @override
  String get nativeDashboardsPeriodLastYear => 'Année dernière';

  @override
  String get nativeDashboardsGrid => 'Grille';

  @override
  String get nativeDashboardsGridHint =>
      'Des cartes en lignes de colonnes égales, réunies en une seule carte.';

  @override
  String get nativeDashboardsBadgeEntity => 'L\'entité du badge';

  @override
  String get nativeDashboardsGridSquare => 'Cellules carrées';

  @override
  String get settingAdaptiveBrightnessTitle => 'Luminosité adaptative';

  @override
  String get settingAdaptiveBrightnessDescription =>
      'Assombrir l\'écran à mesure que la pièce s\'obscurcit, à l\'aide du capteur de lumière ambiante.';

  @override
  String get settingAdaptiveUseEntityTitle =>
      'Utiliser une entité Home Assistant';

  @override
  String get settingAdaptiveUseEntityDescription =>
      'Lire le niveau de lumière de la pièce depuis un capteur Home Assistant.';

  @override
  String get settingAdaptiveLightEntityTitle => 'Entité du capteur de lumière';

  @override
  String get settingAdaptiveLightEntityDescription =>
      'Le capteur Home Assistant qui indique le niveau de lumière en lux.';

  @override
  String get settingAdaptiveMinBrightnessTitle => 'Luminosité minimale';

  @override
  String get settingAdaptiveMinBrightnessDescription =>
      'Luminosité de l\'écran dans une pièce sombre.';

  @override
  String get settingAdaptiveMaxBrightnessTitle => 'Luminosité maximale';

  @override
  String get settingAdaptiveMaxBrightnessDescription =>
      'Luminosité de l\'écran dans une pièce lumineuse.';

  @override
  String get settingAdaptiveDarkLuxTitle => 'Pièce sombre (lx)';

  @override
  String get settingAdaptiveDarkLuxDescription =>
      'Niveau de lumière en dessous duquel (inclus) l\'écran reste à la luminosité minimale.';

  @override
  String get settingAdaptiveBrightLuxTitle => 'Pièce lumineuse (lx)';

  @override
  String get settingAdaptiveBrightLuxDescription =>
      'Niveau de lumière au-dessus duquel (inclus) l\'écran reste à la luminosité maximale.';

  @override
  String get screenAudioAdaptiveHint =>
      'Suivre la lumière de la pièce avec le capteur de lumière ambiante';

  @override
  String get screenAudioAdaptiveNote =>
      'Niveau dans une pièce lumineuse. La luminosité adaptative l\'assombrit à partir de là.';

  @override
  String get screenAudioAdaptiveOwns => 'La luminosité adaptative est activée.';

  @override
  String get screenAudioNoSensor =>
      'Aucun capteur de lumière ambiante sur cet appareil.';

  @override
  String get screenAudioAmbientLight => 'Lumière ambiante';

  @override
  String get screenAudioAmbientHelp =>
      'Ce que lit actuellement le capteur de lumière ambiante.';

  @override
  String get screenAudioNoReading => 'Pas encore de mesure';

  @override
  String screenAudioLux(String lux) {
    return '$lux lx';
  }

  @override
  String screenAudioLuxLast(String lux) {
    return '$lux lx (dernière valeur connue)';
  }

  @override
  String get screenAudioSetsMaximum =>
      'Définit la luminosité maximale : la luminosité adaptative est activée.';

  @override
  String get screenAudioSetsDefault => 'Définit la luminosité par défaut.';

  @override
  String get screenAudioBrightnessCurve => 'Courbe de luminosité';

  @override
  String get screenAudioCurveHint =>
      'Faites glisser un point ou touchez-le pour saisir des valeurs exactes. La lumière Screen dans Home Assistant déplace le point le plus haut et la courbe suit.';

  @override
  String screenAudioCurvePoint(String number) {
    return 'Point $number';
  }

  @override
  String get screenAudioCurveLightLevel => 'Niveau de lumière (lx)';

  @override
  String get screenAudioCurveBrightness => 'Luminosité (%)';

  @override
  String screenAudioCurveLuxRange(String low, String high) {
    return 'Saisissez un niveau de lumière entre $low et $high lx';
  }

  @override
  String screenAudioCurveLevelRange(String low, String high) {
    return 'Saisissez une luminosité de $low % à $high %';
  }

  @override
  String get settingAdaptiveVolumeTitle => 'Activer le volume adaptatif';

  @override
  String get settingAdaptiveVolumeDescription =>
      'Baisser le volume à mesure que la pièce devient plus silencieuse, à l\'aide du microphone.';

  @override
  String get settingAdaptiveVolumeAssistantTitle => 'Assistant';

  @override
  String get settingAdaptiveVolumeAssistantDescription =>
      'Réponses vocales et carillons.';

  @override
  String get settingAdaptiveVolumeMediaTitle => 'Multimédia';

  @override
  String get settingAdaptiveVolumeMediaDescription =>
      'Musique et vidéo. Réglé au démarrage de la lecture.';

  @override
  String get settingAdaptiveVolumeIntercomTitle => 'Interphone';

  @override
  String get settingAdaptiveVolumeIntercomDescription =>
      'Appels. Réglé au début d\'un appel.';

  @override
  String get settingAdaptiveVolumeCurveTitle => 'Courbe de volume';

  @override
  String get settingAdaptiveVolumeCurveSliderDescription =>
      'Le volume à chaque niveau de bruit de la pièce, en pourcentage du curseur de ce volume sous Écran et audio.';

  @override
  String get screenAudioAdaptiveVolume => 'Volume adaptatif';

  @override
  String get screenAudioAdaptiveVolumeHint =>
      'Suivre le bruit de la pièce avec le microphone';

  @override
  String get screenAudioAdaptiveVolumes => 'Volumes';

  @override
  String get screenAudioRoomNoise => 'Bruit de la pièce';

  @override
  String get screenAudioRoomNoiseNote =>
      'Ce que mesure le microphone quand cet appareil est silencieux.';

  @override
  String get screenAudioRoomNoiseHolds =>
      'La mesure est conservée pendant que cet appareil diffuse du son. Les changements dans la pièce pendant la lecture ne sont pas pris en compte.';

  @override
  String get screenAudioRoomNoiseNoReading =>
      'S\'il n\'y a pas de mesure, activez le volume adaptatif ou la détection du mot de réveil et vérifiez que le microphone n\'est pas coupé.';

  @override
  String screenAudioDbfs(String level) {
    return '$level dBFS';
  }

  @override
  String get screenAudioVolumeCurveSliderHint =>
      'Faites glisser un point ou touchez-le pour saisir des valeurs exactes. Les pourcentages s\'appliquent aux curseurs de volume de l\'assistant, multimédia et de l\'interphone sous Écran et audio : à 100 %, le son est au niveau du curseur, et à 50 %, comme avec le curseur à moitié.';

  @override
  String get screenAudioVolumeCurveNoise => 'Bruit de la pièce (dBFS)';

  @override
  String get screenAudioVolumeCurveAssistant => 'Assistant (%)';

  @override
  String get screenAudioVolumeCurveMedia => 'Multimédia (%)';

  @override
  String get screenAudioVolumeCurveIntercom => 'Interphone (%)';

  @override
  String screenAudioVolumeCurveNoiseRange(String low, String high) {
    return 'Saisissez un niveau de bruit entre $low et $high dBFS';
  }

  @override
  String screenAudioVolumeCurveLevelRange(String low, String high) {
    return 'Saisissez un volume de $low % à $high %';
  }

  @override
  String get screenAudioVolumeTest => 'Tester le volume';

  @override
  String get screenAudioVolumeTestAssistant =>
      'Tester le volume de l\'assistant';

  @override
  String get screenAudioVolumeTestAssistantHint =>
      'Lit une annonce Voice Satellite au volume de l\'assistant. Voice Satellite doit être configuré dans Home Assistant.';

  @override
  String get screenAudioVolumeTestMedia => 'Tester le volume multimédia';

  @override
  String get screenAudioVolumeTestMediaHint =>
      'Lit une annonce ESPHome au volume multimédia. Les annonces doivent être activées sous ESPHome.';

  @override
  String get screenAudioVolumeTestMessage =>
      'Voici le volume d\'une annonce en ce moment.';

  @override
  String get settingAudioMicDeviceTitle => 'Microphone';

  @override
  String get settingAudioMicDeviceDescription =>
      'Le microphone utilisé pour la détection du mot de réveil et les échanges vocaux.';

  @override
  String get settingAudioSpeakerDeviceTitle => 'Haut-parleur';

  @override
  String get settingAudioSpeakerDeviceDescription =>
      'Sortie pour les sons de Voice Satellite ; la lecture multimédia suit la sortie audio du système.';

  @override
  String get screenAudioDevices => 'Périphériques audio';

  @override
  String get screenAudioSelectedDevice => 'Périphérique sélectionné';

  @override
  String screenAudioDisconnected(String name) {
    return '$name (non connecté)';
  }

  @override
  String get settingEqualizerEnabledTitle => 'Activer l\'égaliseur';

  @override
  String get settingEqualizerEnabledDescription =>
      'Façonne le son de la musique, de l\'assistant, des carillons et de l\'interphone. Le son des vidéos et du tableau de bord n\'est pas égalisé.';

  @override
  String get settingEqualizerBand1Title => '100 Hz';

  @override
  String get settingEqualizerBand1Description =>
      'Graves. Les petits haut-parleurs saturent vite si on les renforce.';

  @override
  String get settingEqualizerBand2Title => '300 Hz';

  @override
  String get settingEqualizerBand2Description =>
      'Bas médiums. Les atténuer enlève un son de boîte ou trop sourd.';

  @override
  String get settingEqualizerBand3Title => '1 kHz';

  @override
  String get settingEqualizerBand3Description =>
      'Médiums, où se trouve l\'essentiel d\'une voix.';

  @override
  String get settingEqualizerBand4Title => '3 kHz';

  @override
  String get settingEqualizerBand4Description =>
      'Hauts médiums. Les renforcer rend la parole plus claire.';

  @override
  String get settingEqualizerBand5Title => '10 kHz';

  @override
  String get settingEqualizerBand5Description => 'Aigus.';

  @override
  String get settingEqualizerPreampTitle => 'Préampli automatique';

  @override
  String get settingEqualizerPreampDescription =>
      'Baisse le niveau de la valeur du plus fort renforcement pour que le haut-parleur ne sature pas et que l\'annulation d\'écho continue de fonctionner.';

  @override
  String get screenAudioEqualizer => 'Égaliseur';

  @override
  String get screenAudioEqualizerHint => 'Graves, médiums, aigus, préampli';

  @override
  String get settingMicCaptureModeTitle => 'Mode de capture';

  @override
  String get settingMicCaptureModeDescription =>
      'Choisissez Communication vocale si le microphone reste muet ici ou s\'arrête après que le kiosque a joué un son. Certains appareils n\'enregistrent correctement que par leur chemin audio d\'appel.';

  @override
  String get settingMicSoftwareEchoCancellationTitle => 'Annulation d\'écho';

  @override
  String get settingMicSoftwareEchoCancellationDescription =>
      'Retire du microphone les sons émis par le kiosque pour que ni le mot de réveil ni l\'assistant ne les entendent. Laissez-la activée, sauf si un microphone qui annule lui-même son écho sonne moins bien avec elle.';

  @override
  String get settingMicEchoCancellationMethodTitle =>
      'Méthode d\'annulation d\'écho';

  @override
  String get settingMicEchoCancellationMethodDescription =>
      'Automatique teste GTCRN pendant que le kiosque joue des sons et passe à AEC3 s\'il laisse trop d\'écho. Choisissez Automatique pour refaire le test.';

  @override
  String get settingMicNoiseSuppressionTitle => 'Réduction du bruit';

  @override
  String get settingMicNoiseSuppressionDescription =>
      'Supprime le souffle du microphone. Elle modifie ce que le mot de réveil entend, activez-la donc pour un microphone qui souffle.';

  @override
  String get settingMicChannelTitle => 'Canal du microphone';

  @override
  String get settingMicChannelDescription =>
      'Les microphones multicanaux réservent souvent un canal à la reconnaissance vocale ; le sélectionner peut améliorer la détection.';

  @override
  String get settingMicGainDbTitle => 'Gain du microphone';

  @override
  String get settingMicGainDbDescription =>
      'Amplifier ou atténuer le signal du microphone avant tout traitement. Visez un niveau proche de 0,05 dans le testeur de mot de réveil ; trop de gain déforme la voix et nuit à la détection.';

  @override
  String get settingMicCaptureFormatTitle => 'Format de capture';

  @override
  String get settingMicCaptureFormatDescription =>
      'Choisissez Stéréo 48 kHz si le microphone fonctionne dans d\'autres applications mais pas ici : certaines cartes son n\'enregistrent que dans ce format et l\'application le convertit elle-même.';

  @override
  String get screenAudioMicrophoneSettings => 'Paramètres du microphone';

  @override
  String get screenAudioMicrophoneHint =>
      'Annulation d\'écho, bruit, gain, format, niveau en direct';

  @override
  String get screenAudioMicrophoneNote =>
      'Ajustez la capture pour votre microphone et votre pièce. Testez les mots de réveil et les interactions vocales après avoir modifié ces paramètres.';

  @override
  String get screenAudioAutomaticDefault => 'Automatique (par défaut)';

  @override
  String get screenAudioStereo => 'Stéréo 48 kHz';

  @override
  String get screenAudioCaptureRawMicrophone => 'Microphone brut (par défaut)';

  @override
  String get screenAudioCaptureVoiceCommunication => 'Communication vocale';

  @override
  String get screenAudioEchoMethodGtcrnDetected => 'GTCRN (détecté)';

  @override
  String get screenAudioEchoMethodAec3Detected => 'AEC3 (détecté)';

  @override
  String get screenAudioDownmix => 'Sous-mixage (par défaut)';

  @override
  String screenAudioChannel(String channel) {
    return 'Canal $channel';
  }

  @override
  String screenAudioChannelMissing(String channel) {
    return 'Canal $channel (absent sur ce microphone)';
  }

  @override
  String get screenAudioMicrophoneLevel => 'Niveau du microphone';

  @override
  String get screenAudioMicrophoneLevelHelp =>
      'Parlez depuis l\'endroit où vous utilisez l\'appareil ; ajustez le gain jusqu\'à ce qu\'une voix normale culmine vers la fin de la zone verte.';

  @override
  String get settingBrowserCutoutModeTitle => 'Encoche d\'affichage';

  @override
  String get settingBrowserCutoutModeDescription =>
      'Comment traiter la zone de l\'écran autour d\'une encoche ou d\'un trou de caméra. Choisissez « Éviter l\'encoche » si la caméra se trouve au-dessus de boutons en haut du tableau de bord.';

  @override
  String get settingScreenOrientationTitle => 'Orientation de l\'écran';

  @override
  String get settingScreenOrientationDescription =>
      'Forcer l\'écran dans une orientation. Utilisez ceci sur un appareil sans capteur de rotation, ou installé d\'une façon que le capteur interprète mal.';

  @override
  String get settingScreenHideStatusBarTitle => 'Masquer la barre d\'état';

  @override
  String get settingScreenHideStatusBarDescription =>
      'Désactivez cette option pour garder l\'horloge et les icônes de notification en haut de l\'écran. Le mode kiosque la masque toujours.';

  @override
  String get settingScreenHideNavigationBarTitle =>
      'Masquer la barre de navigation';

  @override
  String get settingScreenHideNavigationBarDescription =>
      'Désactivez cette option pour garder les boutons de navigation à l\'écran, ainsi que la barre des tâches sur les tablettes. Le mode kiosque la masque toujours.';

  @override
  String get settingScreenShowOnLockScreenTitle =>
      'Afficher par-dessus l\'écran de verrouillage';

  @override
  String get settingScreenShowOnLockScreenDescription =>
      'Affiche le tableau de bord par-dessus un écran de verrouillage protégé par un code PIN, un schéma ou un mot de passe. Le reste de l\'appareil reste verrouillé.';

  @override
  String get settingKeepScreenOnTitle => 'Garder l\'écran allumé';

  @override
  String get settingKeepScreenOnDescription =>
      'Empêcher le système d\'exploitation d\'éteindre l\'écran.';

  @override
  String get settingSetBrightnessOnLaunchTitle =>
      'Définir la luminosité au démarrage';

  @override
  String get settingSetBrightnessOnLaunchDescription =>
      'Appliquer la luminosité par défaut à chaque démarrage de l\'application.';

  @override
  String get settingDefaultBrightnessTitle => 'Luminosité par défaut';

  @override
  String get settingDefaultBrightnessDescription =>
      'Luminosité de l\'écran appliquée au démarrage de l\'application. Déplacer le curseur l\'applique immédiatement.';

  @override
  String get screenAudioScreen => 'Écran';

  @override
  String get screenAudioCutoutAlways => 'Utiliser la zone de l\'encoche';

  @override
  String get screenAudioCutoutShort => 'Bords courts uniquement';

  @override
  String get screenAudioCutoutDefault => 'Valeur par défaut du système';

  @override
  String get screenAudioCutoutNever => 'Éviter l\'encoche';

  @override
  String get screenAudioAutomatic => 'Automatique';

  @override
  String get screenAudioLandscape => 'Paysage';

  @override
  String get screenAudioReverseLandscape => 'Paysage inversé';

  @override
  String get screenAudioPortrait => 'Portrait';

  @override
  String get screenAudioReversePortrait => 'Portrait inversé';

  @override
  String get screenAudioPermission => 'Autorisation';

  @override
  String get screenAudioBrightnessFallback =>
      'La luminosité utilise une solution de secours';

  @override
  String get screenAudioBrightnessPermission =>
      'Sans l\'autorisation « Modifier les paramètres système », les changements de luminosité ne font qu\'assombrir cette application au lieu de régler la luminosité réelle de l\'écran.';

  @override
  String get screenAudioBrightnessPermissionRemote =>
      'Sans l\'autorisation « Modifier les paramètres système », les changements de luminosité ne font qu\'assombrir l\'application au lieu de régler la luminosité réelle de l\'écran.';

  @override
  String get screenAudioAlwaysOn => 'Affichage toujours actif';

  @override
  String get screenAudioAlwaysOnClock =>
      'Cet appareil garde une horloge tamisée allumée';

  @override
  String get screenAudioAlwaysOnHelp =>
      'Éteindre l\'écran met l\'appareil en veille, mais l\'affichage toujours actif rallume l\'écran de verrouillage et aucune application ne peut l\'en empêcher. Désactivez « Toujours afficher l\'heure et les infos » dans les paramètres Android, sous Affichage, près des options de l\'écran de verrouillage ; certaines ROM l\'appellent « always-on display ». L\'entité écran de Home Assistant reste indisponible tant que ce n\'est pas fait.';

  @override
  String get settingMediaVolumeTitle => 'Volume multimédia';

  @override
  String get settingMediaVolumeDescription =>
      'La musique et la vidéo sont lues à cette proportion du volume principal. Le volume du lecteur Sendspin dans Music Assistant déplace ce curseur.';

  @override
  String get settingAssistantVolumeTitle => 'Volume de l\'assistant';

  @override
  String get settingAssistantVolumeDescription =>
      'Les réponses vocales et les carillons sont lus à cette proportion du volume principal, indépendamment du volume multimédia.';

  @override
  String get settingIntercomVolumeTitle => 'Volume de l\'interphone';

  @override
  String get settingIntercomVolumeDescription =>
      'La voix et les annonces de l\'autre kiosque sont lues à cette proportion du volume principal.';

  @override
  String get screenAudioVolume => 'Volume audio';

  @override
  String get screenAudioMasterVolume => 'Volume principal';

  @override
  String get screenAudioMasterHelp =>
      'Le volume de l\'appareil. Les volumes multimédia, interphone et assistant sont proportionnels à celui-ci.';

  @override
  String get settingScreensaverBlackHideExtrasTitle =>
      'Masquer tous les extras';

  @override
  String get settingScreensaverBlackHideExtrasDescription =>
      'Garde l\'écran entièrement noir : pas de petite horloge, d\'entités « En un coup d\'œil », ni d\'autres superpositions.';

  @override
  String get screensaverBlackSection => 'Économiseur d\'écran noir';

  @override
  String get settingScreensaverCelestialLocationTitle => 'Emplacement';

  @override
  String get settingScreensaverCelestialLocationDescription =>
      'L’endroit d’où le ciel est observé.';

  @override
  String get settingScreensaverCelestialEntityTitle => 'Entité';

  @override
  String get settingScreensaverCelestialEntityDescription =>
      'Une personne, un traceur d’appareil ou une zone avec un emplacement.';

  @override
  String get settingScreensaverCelestialCoordinatesTitle => 'Coordonnées';

  @override
  String get settingScreensaverCelestialCoordinatesDescription =>
      'Latitude et longitude, par exemple 40.71, -74.01.';

  @override
  String get settingScreensaverCelestialTerrainTitle => 'Paysage';

  @override
  String get settingScreensaverCelestialTerrainDescription =>
      'Le relief le long de l’horizon.';

  @override
  String get settingScreensaverCelestialFollowDeviceTitle =>
      'Pointer vers le ciel';

  @override
  String get settingScreensaverCelestialFollowDeviceDescription =>
      'Levez l’appareil et le ciel à l’écran tourne avec lui, pour identifier ce que vous regardez. Nécessite un capteur de boussole.';

  @override
  String get settingScreensaverCelestialDaytimeTitle => 'Ciel de jour';

  @override
  String get settingScreensaverCelestialDaytimeDescription =>
      'Éclaircir le ciel et estomper les étoiles quand le Soleil est levé. Désactivez pour afficher le ciel nocturne toute la journée.';

  @override
  String get settingScreensaverCelestialMilkyWayTitle => 'Voie lactée';

  @override
  String get settingScreensaverCelestialMilkyWayDescription =>
      'Afficher la lueur de notre galaxie dans le ciel nocturne.';

  @override
  String get settingScreensaverCelestialPlanetsTitle => 'Planètes';

  @override
  String get settingScreensaverCelestialPlanetsDescription =>
      'Afficher les planètes là où elles se trouvent ce soir.';

  @override
  String get settingScreensaverCelestialDeepSkyTitle =>
      'Galaxies et nébuleuses';

  @override
  String get settingScreensaverCelestialDeepSkyDescription =>
      'Afficher la galaxie d’Andromède, la nébuleuse d’Orion et d’autres objets visibles sans télescope.';

  @override
  String get settingScreensaverCelestialLightPollutionTitle =>
      'Pollution lumineuse';

  @override
  String get settingScreensaverCelestialLightPollutionDescription =>
      'Simuler la lueur des lumières de la ville. Les valeurs élevées masquent les étoiles les plus faibles et la Voie lactée.';

  @override
  String get settingScreensaverCelestialTwinkleTitle =>
      'Scintillement des étoiles';

  @override
  String get settingScreensaverCelestialTwinkleDescription =>
      'Faire scintiller les étoiles, surtout près de l’horizon. Désactivez pour économiser de l’énergie.';

  @override
  String get settingScreensaverCelestialLargeMoonTitle => 'Lune agrandie';

  @override
  String get settingScreensaverCelestialLargeMoonDescription =>
      'Dessiner la Lune à trois fois sa taille réelle et le Soleil au double, pour bien voir la phase.';

  @override
  String get settingScreensaverCelestialLinesTitle =>
      'Tracés des constellations';

  @override
  String get settingScreensaverCelestialLinesDescription =>
      'Relier les étoiles de chaque constellation.';

  @override
  String get settingScreensaverCelestialConstellationNamesTitle =>
      'Noms des constellations';

  @override
  String get settingScreensaverCelestialConstellationNamesDescription =>
      'Nommer les constellations. Davantage apparaissent en zoomant.';

  @override
  String get settingScreensaverCelestialNamesTitle =>
      'Noms des étoiles et des planètes';

  @override
  String get settingScreensaverCelestialNamesDescription =>
      'Nommer le Soleil, la Lune, les planètes, les étoiles les plus brillantes et les galaxies. Davantage d’étoiles sont nommées en zoomant.';

  @override
  String get settingScreensaverCelestialCompassTitle => 'Points cardinaux';

  @override
  String get settingScreensaverCelestialCompassDescription =>
      'Indiquer le nord, l’est, le sud et l’ouest sur l’horizon.';

  @override
  String get settingScreensaverCelestialLabelScaleTitle =>
      'Taille des étiquettes';

  @override
  String get settingScreensaverCelestialLabelScaleDescription =>
      'Ajuste la taille des étiquettes du ciel de 50 à 200 pour cent.';

  @override
  String get settingScreensaverCelestialControlCoordinatesTitle => 'Position';

  @override
  String get settingScreensaverCelestialControlCoordinatesDescription =>
      'Affiche la latitude et la longitude depuis lesquelles le ciel est vu.';

  @override
  String get settingScreensaverCelestialControlAzimuthTitle => 'Azimut';

  @override
  String get settingScreensaverCelestialControlAzimuthDescription =>
      'Affiche la direction cardinale vers laquelle pointe le centre de l’écran.';

  @override
  String get settingScreensaverCelestialControlAltitudeTitle => 'Hauteur';

  @override
  String get settingScreensaverCelestialControlAltitudeDescription =>
      'Affiche la hauteur du centre de l’écran au-dessus de l’horizon.';

  @override
  String get settingScreensaverCelestialControlFovTitle => 'Champ de vision';

  @override
  String get settingScreensaverCelestialControlFovDescription =>
      'Affiche la part du ciel que couvre l’écran, en degrés.';

  @override
  String get settingScreensaverCelestialControlTimeTitle => 'Heure';

  @override
  String get settingScreensaverCelestialControlTimeDescription =>
      'Affiche l’heure du ciel, avec un bouton Maintenant après un accéléré.';

  @override
  String get settingScreensaverCelestialControlTimelapseTitle => 'Accéléré';

  @override
  String get settingScreensaverCelestialControlTimelapseDescription =>
      'Accélère le temps pour voir le ciel tourner. Touchez pour changer la vitesse.';

  @override
  String get settingScreensaverCelestialControlPointAtSkyTitle =>
      'Bouton Pointer vers le ciel';

  @override
  String get settingScreensaverCelestialControlPointAtSkyDescription =>
      'Active et désactive Pointer vers le ciel. N’apparaît que sur les appareils avec boussole.';

  @override
  String get settingScreensaverCelestialControlMoonPhaseTitle =>
      'Phase de la Lune';

  @override
  String get settingScreensaverCelestialControlMoonPhaseDescription =>
      'Affiche la phase de la Lune et sa part éclairée.';

  @override
  String get settingScreensaverCelestialControlScaleTitle =>
      'Taille des commandes';

  @override
  String get settingScreensaverCelestialControlScaleDescription =>
      'Ajuste la taille des commandes de 50 à 200 pour cent.';

  @override
  String get screensaverModeCelestial => 'Céleste';

  @override
  String get screensaverCelestialTerrainHills => 'Collines';

  @override
  String get screensaverCelestialTerrainMountains => 'Montagnes';

  @override
  String get screensaverCelestialTerrainPlains => 'Plaines';

  @override
  String get screensaverCelestialTerrainNone => 'Aucun';

  @override
  String get screensaverCelestialLocationGps => 'GPS';

  @override
  String get screensaverCelestialLocationHaHome =>
      'Domicile dans Home Assistant';

  @override
  String get screensaverCelestialLocationHaEntity => 'Entité Home Assistant';

  @override
  String get screensaverCelestialLocationManual => 'Manuel';

  @override
  String get screensaverCelestialCurrentLocation => 'Emplacement actuel';

  @override
  String get screensaverCelestialNoGpsReceiver =>
      'Cet appareil n’a pas de récepteur GPS.';

  @override
  String get screensaverCelestialLocationPermission =>
      'Autorisation de localisation non accordée.';

  @override
  String get screensaverCelestialNoGpsFix => 'Pas encore de position GPS.';

  @override
  String get screensaverCelestialNoHomeZone =>
      'Home Assistant n’a pas de zone domicile.';

  @override
  String get screensaverCelestialHaNotConnected =>
      'Home Assistant n’est pas connecté.';

  @override
  String get screensaverCelestialPickEntity =>
      'Choisissez une entité avec un emplacement.';

  @override
  String get screensaverCelestialEntityNoLocation =>
      'Cette entité n’a pas d’emplacement.';

  @override
  String get screensaverCelestialPage => 'Économiseur d’écran Céleste';

  @override
  String get screensaverCelestialSummary =>
      'Lieu, paysage, ciel, étiquettes, commandes';

  @override
  String get screensaverCelestialSkyGroup => 'Ciel';

  @override
  String get screensaverCelestialLabelsGroup => 'Étiquettes';

  @override
  String get screensaverCelestialControlsGroup => 'Commandes';

  @override
  String get screensaverCelestialLocationGrantMissing =>
      'Sans cela, le récepteur GPS ne peut pas être lu et le ciel n’a pas d’emplacement.';

  @override
  String get screensaverCelestialLocationGrantReady =>
      'Le ciel peut suivre le récepteur GPS.';

  @override
  String get screensaverCelestialCoordinatesInvalid =>
      'Saisissez une latitude et une longitude, par exemple 40.71, -74.01';

  @override
  String get screensaverCelestialNoLocation =>
      'Choisissez un emplacement dans Paramètres > Économiseur d’écran > Céleste.';

  @override
  String get screensaverCelestialWaitingForGps =>
      'En attente d’une position GPS...';

  @override
  String get screensaverCelestialDoubleTapHint =>
      'Touchez deux fois pour fermer';

  @override
  String get screensaverCelestialCalibrate =>
      'Déplacez l’appareil en dessinant un huit pour calibrer la boussole.';

  @override
  String get celestialSun => 'Soleil';

  @override
  String get celestialMoon => 'Lune';

  @override
  String get celestialMercury => 'Mercure';

  @override
  String get celestialVenus => 'Vénus';

  @override
  String get celestialMars => 'Mars';

  @override
  String get celestialJupiter => 'Jupiter';

  @override
  String get celestialSaturn => 'Saturne';

  @override
  String get celestialUranus => 'Uranus';

  @override
  String get celestialNeptune => 'Neptune';

  @override
  String get celestialAndromedaGalaxy => 'Galaxie d’Andromède';

  @override
  String get celestialTriangulumGalaxy => 'Galaxie du Triangle';

  @override
  String get celestialLargeMagellanicCloud => 'Grand Nuage de Magellan';

  @override
  String get celestialSmallMagellanicCloud => 'Petit Nuage de Magellan';

  @override
  String get celestialOrionNebula => 'Nébuleuse d’Orion';

  @override
  String get celestialLagoonNebula => 'Nébuleuse de la Lagune';

  @override
  String get celestialCarinaNebula => 'Nébuleuse de la Carène';

  @override
  String get celestialPleiades => 'Pléiades';

  @override
  String get celestialBeehiveCluster => 'Amas de la Ruche';

  @override
  String get celestialDoubleCluster => 'Double amas de Persée';

  @override
  String get celestialOmegaCentauri => 'Omega Centauri';

  @override
  String get celestialTucanae47 => '47 Tucanae';

  @override
  String get celestialCompassNorth => 'N';

  @override
  String get celestialCompassEast => 'E';

  @override
  String get celestialCompassSouth => 'S';

  @override
  String get celestialCompassWest => 'O';

  @override
  String get celestialCompassNorthEast => 'NE';

  @override
  String get celestialCompassSouthEast => 'SE';

  @override
  String get celestialCompassSouthWest => 'SO';

  @override
  String get celestialCompassNorthWest => 'NO';

  @override
  String get celestialAzimuthShort => 'Az';

  @override
  String get celestialAltitudeShort => 'Haut.';

  @override
  String get celestialFovShort => 'CdV';

  @override
  String get celestialNow => 'Maintenant';

  @override
  String get celestialMoonNew => 'Nouvelle lune';

  @override
  String get celestialMoonWaxingCrescent => 'Premier croissant';

  @override
  String get celestialMoonFirstQuarter => 'Premier quartier';

  @override
  String get celestialMoonWaxingGibbous => 'Gibbeuse croissante';

  @override
  String get celestialMoonFull => 'Pleine lune';

  @override
  String get celestialMoonWaningGibbous => 'Gibbeuse décroissante';

  @override
  String get celestialMoonLastQuarter => 'Dernier quartier';

  @override
  String get celestialMoonWaningCrescent => 'Dernier croissant';

  @override
  String get settingScreensaverClockStyleTitle => 'Style';

  @override
  String get settingScreensaverClockStyleDescription =>
      'Comment l\'horloge est dessinée.';

  @override
  String get settingScreensaverClockVerticalTitle => 'Mode vertical';

  @override
  String get settingScreensaverClockVerticalDescription =>
      'Empiler les heures au-dessus des minutes, pour les écrans en portrait.';

  @override
  String get settingScreensaverClockFontTitle => 'Famille de police';

  @override
  String get settingScreensaverClockFontDescription =>
      'La police avec laquelle l\'horloge est dessinée.';

  @override
  String get settingScreensaverClockFontWeightTitle => 'Graisse de police';

  @override
  String get settingScreensaverClockFontWeightDescription =>
      'Épaisseur des chiffres de l\'horloge. Par défaut, chaque police garde sa propre graisse.';

  @override
  String get settingScreensaverClock24hTitle => 'Horloge 24 heures';

  @override
  String get settingScreensaverClock24hDescription =>
      'Afficher une heure au format 24 heures plutôt qu\'AM/PM.';

  @override
  String get settingScreensaverClockSecondsTitle => 'Afficher les secondes';

  @override
  String get settingScreensaverClockSecondsDescription =>
      'Inclure les secondes dans l\'horloge.';

  @override
  String get settingScreensaverClockDateTitle => 'Afficher la date';

  @override
  String get settingScreensaverClockDateDescription =>
      'Afficher le jour de la semaine et la date sous l\'horloge.';

  @override
  String get settingScreensaverClockScaleTitle => 'Taille de l\'horloge';

  @override
  String get settingScreensaverClockScaleDescription =>
      'Ajuster la taille de l\'horloge de 50 à 300 % pour cet écran.';

  @override
  String get settingScreensaverClockColorTitle => 'Couleur de l\'horloge';

  @override
  String get settingScreensaverClockColorDescription =>
      'La couleur du texte de l\'horloge.';

  @override
  String get settingScreensaverClockBgColorTitle => 'Couleur d\'arrière-plan';

  @override
  String get settingScreensaverClockBgColorDescription =>
      'La couleur derrière l\'horloge.';

  @override
  String get settingScreensaverClockBackgroundTitle => 'Photo d\'arrière-plan';

  @override
  String get settingScreensaverClockBackgroundDescription =>
      'Afficher une photo derrière l\'horloge au lieu de la couleur unie. Indiquez le chemin d\'une image sur l\'appareil, ou l\'URL d\'une image que l\'appareil récupère.';

  @override
  String get settingScreensaverClockBackgroundRefreshTitle =>
      'Actualiser l\'arrière-plan depuis l\'URL';

  @override
  String get settingScreensaverClockBackgroundRefreshDescription =>
      'Minutes entre deux récupérations d\'un arrière-plan défini par URL. 0 ne le récupère qu\'à l\'enregistrement du paramètre.';

  @override
  String get settingScreensaverFlipDigitColorTitle => 'Couleur des chiffres';

  @override
  String get settingScreensaverFlipDigitColorDescription =>
      'La couleur des chiffres à bascule.';

  @override
  String get settingScreensaverFlipBgColorTitle => 'Couleur des cartes';

  @override
  String get settingScreensaverFlipBgColorDescription =>
      'La couleur des cartes.';

  @override
  String get settingScreensaverFlipBackdropColorTitle =>
      'Couleur d\'arrière-plan';

  @override
  String get settingScreensaverFlipBackdropColorDescription =>
      'La couleur derrière les cartes.';

  @override
  String get settingScreensaverRollerDigitColorTitle => 'Couleur des chiffres';

  @override
  String get settingScreensaverRollerDigitColorDescription =>
      'La couleur des chiffres défilants.';

  @override
  String get settingScreensaverRollerBgColorTitle => 'Couleur d\'arrière-plan';

  @override
  String get settingScreensaverRollerBgColorDescription =>
      'La couleur derrière les chiffres.';

  @override
  String get settingScreensaverHandNumbersTitle => 'Chiffres';

  @override
  String get settingScreensaverHandNumbersDescription =>
      'Les heures que le cadran affiche en chiffres.';

  @override
  String get settingScreensaverHandSecondsTitle => 'Afficher la trotteuse';

  @override
  String get settingScreensaverHandSecondsDescription =>
      'Dessiner une trotteuse sur le cadran.';

  @override
  String get settingScreensaverHandColorTitle => 'Couleur de l\'horloge';

  @override
  String get settingScreensaverHandColorDescription =>
      'La couleur des aiguilles, des chiffres et des graduations.';

  @override
  String get settingScreensaverHandBgColorTitle => 'Couleur d\'arrière-plan';

  @override
  String get settingScreensaverHandBgColorDescription =>
      'La couleur derrière l\'horloge.';

  @override
  String get settingScreensaverClockNightTitle => 'Mode nuit';

  @override
  String get settingScreensaverClockNightDescription =>
      'Changer la couleur de l\'horloge quand la pièce est sombre.';

  @override
  String get settingScreensaverClockNightLuxTitle => 'Niveau de lumière';

  @override
  String get settingScreensaverClockNightLuxDescription =>
      'À ce niveau de lumière ou en dessous, l\'horloge prend la couleur de nuit.';

  @override
  String get settingScreensaverClockNightColorTitle => 'Couleur de nuit';

  @override
  String get settingScreensaverClockNightColorDescription =>
      'La couleur de l\'horloge et des widgets dans l\'obscurité.';

  @override
  String get settingScreensaverClockNightBgColorTitle => 'Arrière-plan de nuit';

  @override
  String get settingScreensaverClockNightBgColorDescription =>
      'La couleur derrière l\'horloge dans l\'obscurité.';

  @override
  String get settingScreensaverClockNightHideBackgroundTitle =>
      'Masquer la photo d\'arrière-plan';

  @override
  String get settingScreensaverClockNightHideBackgroundDescription =>
      'Utiliser la couleur d\'arrière-plan de nuit au lieu de la photo tant que le mode nuit est actif.';

  @override
  String get settingScreensaverClockNightHideWidgetsTitle =>
      'Masquer les widgets et En un coup d\'œil';

  @override
  String get settingScreensaverClockNightHideWidgetsDescription =>
      'Afficher uniquement l\'horloge tant que le mode nuit est actif.';

  @override
  String get settingScreensaverClockNightCardColorTitle =>
      'Couleur des cartes de nuit';

  @override
  String get settingScreensaverClockNightCardColorDescription =>
      'La couleur des cartes à bascule dans l\'obscurité.';

  @override
  String get screensaverClockSection => 'Économiseur d\'écran horloge';

  @override
  String get screensaverClockHint =>
      'Style, police, taille, couleurs, mode nuit, photo d\'arrière-plan';

  @override
  String get screensaverStyleDigital => 'Horloge numérique';

  @override
  String get screensaverStyleFlip => 'Horloge à bascule';

  @override
  String get screensaverStyleRoller => 'Horloge à rouleaux';

  @override
  String get screensaverStyleHand => 'Horloge à aiguilles';

  @override
  String get screensaverHandNumbersQuarters => '12, 3, 6 et 9';

  @override
  String get screensaverHandNumbersAll => 'Toutes les heures';

  @override
  String get screensaverFontDefault => 'Par défaut';

  @override
  String get screensaverFontLight => 'Légère';

  @override
  String get screensaverFontRegular => 'Normale';

  @override
  String get screensaverFontMedium => 'Moyenne';

  @override
  String get screensaverFontBold => 'Grasse';

  @override
  String get screensaverFontBlack => 'Extra grasse';

  @override
  String get screensaverNoPhoto => 'Aucune photo sélectionnée';

  @override
  String get screensaverBackgroundHint =>
      'Chemin vers une image sur l\'appareil, ou une URL d\'image';

  @override
  String get screensaverImageUrlError => 'Saisissez une URL d\'image complète';

  @override
  String get screensaverRefreshError =>
      'Saisissez un nombre entier de minutes entre 0 et 1440';

  @override
  String screensaverMaxCharacters(String count) {
    return 'Utilisez au maximum $count caractères';
  }

  @override
  String get settingScreensaverClockAmPmTitle => 'Afficher AM/PM';

  @override
  String get settingScreensaverClockAmPmDescription =>
      'Ajouter AM ou PM après l\'heure.';

  @override
  String get settingScreensaverClockNightTurnOffMinutesTitle =>
      'Éteindre l\'écran la nuit après';

  @override
  String get settingScreensaverClockNightTurnOffMinutesDescription =>
      'Éteint l\'écran une fois le mode nuit actif depuis la durée définie et le rallume quand la pièce s\'éclaire. Réglez sur 0 pour garder l\'écran allumé. Nécessite l\'autorisation Administrateur de l\'appareil.';

  @override
  String get screensaverNightTurnOffWarning =>
      'Une fois que l\'affichage s\'éteint réellement, la gestion de l\'alimentation propre à la tablette prend le relais. De nombreux modèles Android se comportent alors mal : le Wi-Fi somnole ou se coupe, les entités Home Assistant deviennent indisponibles, l\'accès à la caméra peut être révoqué et certains modèles arrêtent les applications en arrière-plan. Certains capteurs de luminosité cessent aussi de transmettre leurs mesures quand l\'écran est éteint, si bien que l\'écran peut ne pas se rallumer de lui-même quand la pièce s\'éclaire. Le comportement dépend du fabricant.\n\nL\'alternative fiable est « Utiliser un écran noir à la place ». Le panneau paraît tout aussi sombre et l\'application garde le contrôle total.';

  @override
  String get screensaverOverlayEntity => 'Entité';

  @override
  String get screensaverOverlayNotSet => 'Non défini';

  @override
  String get screensaverOverlayName => 'Nom';

  @override
  String get screensaverOverlayNameHelp =>
      'Laissez vide pour utiliser le nom Home Assistant.';

  @override
  String get screensaverOverlayValue => 'Valeur affichée';

  @override
  String get screensaverOverlayTapAction => 'Action d\'appui';

  @override
  String get screensaverOverlayShowConfirmation => 'Afficher la confirmation';

  @override
  String get screensaverOverlayShowConfirmationHelp =>
      'Affiche un message lorsque l\'action s\'exécute. Les erreurs s\'affichent toujours.';

  @override
  String get screensaverOverlayState => 'État';

  @override
  String get screensaverOverlayEntityRequired => 'Choisissez une entité.';

  @override
  String get screensaverOverlaySearching => 'Recherche…';

  @override
  String get screensaverOverlayUnreachable =>
      'Impossible de joindre Home Assistant';

  @override
  String get screensaverOverlayNoAnswer => 'L\'appareil n\'a pas répondu.';

  @override
  String get settingScreensaverDismissOnFaceTitle => 'Fermer sur visage';

  @override
  String get settingScreensaverDismissOnFaceDescription =>
      'Réveiller l\'écran quand quelqu\'un regarde le kiosque, pas sur simple mouvement. La caméra ne fonctionne que pendant l\'économiseur d\'écran. ATTENTION : nécessite un visage éclairé ; dans l\'obscurité, programmez plutôt la détection de mouvement.';

  @override
  String get settingScreensaverDismissOnFaceScreenOffOnlyTitle =>
      'Uniquement quand l\'écran est éteint';

  @override
  String get settingScreensaverDismissOnFaceScreenOffOnlyDescription =>
      'Garder l\'économiseur d\'écran visible quand un visage est détecté alors que l\'écran est allumé. Une fois l\'écran éteint, la détection réveille le tableau de bord. Toucher l\'écran ferme toujours l\'économiseur d\'écran.';

  @override
  String get settingScreensaverPostponeOnFaceTitle =>
      'Reporter l\'économiseur d\'écran sur visage';

  @override
  String get settingScreensaverPostponeOnFaceDescription =>
      'Retarder l\'activation de l\'économiseur d\'écran tant que quelqu\'un regarde le kiosque. ATTENTION : garde la caméra en fonctionnement en permanence, avec en plus la détection de visage et son coût en CPU.';

  @override
  String get settingFaceSensitivityTitle => 'Sensibilité au visage';

  @override
  String get settingFaceSensitivityDescription =>
      'Une valeur plus élevée réveille l\'écran pour des visages plus petits ou plus éloignés. 1 nécessite un visage proche de l\'écran ; 100 réagit à tout visage que la caméra peut distinguer.';

  @override
  String get screensaverDetectionFacePage => 'Détection de visage';

  @override
  String get screensaverDetectionFaceHint =>
      'Fermer l\'économiseur d\'écran quand quelqu\'un le regarde';

  @override
  String get screensaverDetectionMotionPrecedence =>
      '« Fermer sur mouvement » est activé et prend le dessus : la détection de visage reste inactive tant qu\'il n\'est pas désactivé.';

  @override
  String get screensaverDetectionFaceTuning =>
      'La fréquence d\'images, le choix de la caméra et le délai de démarrage se règlent dans les paramètres de la Caméra.';

  @override
  String get screensaverDetectionAndroidUnsupported =>
      'Non disponible sur cette version d\'Android.';

  @override
  String get screensaverDetectionX86Unsupported =>
      'Non disponible sur les appareils x86.';

  @override
  String get settingScreensaverFaceWhoTitle => 'Détecter les visages';

  @override
  String get settingScreensaverFaceWhoDescription =>
      'Avec Personnes choisies, seules les personnes choisies ci-dessous ferment ou repoussent l\'économiseur d\'écran.';

  @override
  String get screensaverFaceWhoOptionAnyone => 'Tout le monde';

  @override
  String get screensaverFaceWhoOptionPeople => 'Personnes choisies';

  @override
  String get settingScreensaverFacePeopleTitle => 'Personnes';

  @override
  String get settingScreensaverFacePeopleDescription =>
      'Choisissez qui peut fermer ou repousser l\'économiseur d\'écran en regardant le kiosque. Si personne n\'est choisi, toute personne reconnue le peut.';

  @override
  String get screensaverFacePeopleNone => 'Toute personne reconnue';

  @override
  String get screensaverGroundControlVisionMatch =>
      'Ground Control Vision Match';

  @override
  String get settingScreensaverFaceLockTitle =>
      'Seules les personnes choisies le ferment';

  @override
  String get settingScreensaverFaceLockDescription =>
      'Le toucher, les boutons, le mouvement, les capteurs et les gestes de toute autre personne ne ferment plus l\'économiseur d\'écran. Kiosk Satellite et Home Assistant le peuvent toujours.';

  @override
  String get settingScreensaverFaceDarkLooksTitle =>
      'Rechercher les visages dans le noir';

  @override
  String get settingScreensaverFaceDarkLooksDescription =>
      'Rechercher les visages chaque seconde tant que la pièce est sombre, même si rien ne bouge.';

  @override
  String get settingScreensaverFaceLightTitle => 'Éclairage du visage';

  @override
  String get settingScreensaverFaceLightDescription =>
      'Allumer une lumière quand un visage tourné vers le kiosque est trop sombre pour être reconnu.';

  @override
  String get settingScreensaverFaceLightSourceTitle => 'Lumière';

  @override
  String get settingScreensaverFaceLightSourceDescription =>
      'L\'éclairage par l\'écran s\'affiche par-dessus l\'économiseur d\'écran. La lampe torche est le flash de la caméra.';

  @override
  String get screensaverFaceLightScreen => 'Éclairage par l\'écran';

  @override
  String get settingScreensaverFaceLightBrightnessTitle =>
      'Luminosité de l\'éclairage par l\'écran';

  @override
  String get settingScreensaverFaceLightBrightnessDescription =>
      'La luminosité maximale de l\'éclairage par l\'écran.';

  @override
  String get settingScreensaverFaceLightFadeTitle =>
      'Apparition progressive de l\'éclairage par l\'écran';

  @override
  String get settingScreensaverFaceLightFadeDescription =>
      'Le temps que met l\'éclairage par l\'écran à atteindre sa luminosité.';

  @override
  String get settingFacePreviewTitle => 'Afficher l\'aperçu caméra';

  @override
  String get settingFacePreviewDescription =>
      'Afficher un petit aperçu rond en direct de la caméra dans un coin de l\'écran pendant quelques secondes lorsqu\'un visage réveille le kiosque.';

  @override
  String get settingFacePreviewSecondsTitle => 'Durée de l\'aperçu';

  @override
  String get settingFacePreviewSecondsDescription =>
      'Durée d\'affichage de l\'aperçu à l\'écran.';

  @override
  String get settingFacePreviewScaleTitle => 'Mise à l\'échelle de l\'aperçu';

  @override
  String get settingFacePreviewScaleDescription =>
      'Ajuste la taille de l\'aperçu à votre écran.';

  @override
  String get settingFacePreviewPositionTitle => 'Position de l\'aperçu';

  @override
  String get settingFacePreviewPositionDescription =>
      'Dans quel coin l\'aperçu apparaît.';

  @override
  String get screensaverDetectionPreviewSection => 'Aperçu caméra';

  @override
  String get facePreviewRecognized => 'Reconnu';

  @override
  String get settingScreensaverEnabledTitle => 'Économiseur d\'écran';

  @override
  String get settingScreensaverEnabledDescription =>
      'Assombrir l\'écran ou l\'afficher en noir après une période d\'inactivité.';

  @override
  String get settingScreensaverTimeoutSecondsTitle =>
      'Délai d\'inactivité (secondes)';

  @override
  String get settingScreensaverTimeoutSecondsDescription =>
      'Période d\'inactivité avant le démarrage de l\'économiseur d\'écran.';

  @override
  String get settingScreensaverFadeTitle =>
      'Fondu à l\'ouverture et à la fermeture';

  @override
  String get settingScreensaverFadeDescription =>
      'L\'économiseur d\'écran apparaît en fondu sur le tableau de bord et disparaît en fondu à sa fermeture. Ne s\'applique pas aux économiseurs d\'écran Média Home Assistant, Site web et Flux de caméras.';

  @override
  String get settingScreensaverModeTitle => 'Mode de l\'économiseur d\'écran';

  @override
  String get settingScreensaverModeDescription =>
      'Ce que l\'économiseur d\'écran affiche après le délai d\'inactivité. « Tamisé » se contente de baisser le rétroéclairage et laisse le tableau de bord à l\'écran.';

  @override
  String get settingScreensaverPixelShiftTitle => 'Décalage de pixels';

  @override
  String get settingScreensaverPixelShiftDescription =>
      'Déplace légèrement l\'image chaque minute pour protéger les écrans OLED. Sans effet pour l\'économiseur d\'écran noir, dont les pixels sont déjà éteints.';

  @override
  String get settingScreensaverFollowAnimationScaleTitle =>
      'Suivre les paramètres d\'animation d\'Android';

  @override
  String get settingScreensaverFollowAnimationScaleDescription =>
      'Met en pause les économiseurs d\'écran animés quand les animations d\'Android sont désactivées.';

  @override
  String get settingScreensaverDimLevelTitle => 'Niveau de tamisage';

  @override
  String get settingScreensaverDimLevelDescription =>
      'Luminosité de l\'écran pendant le tamisage de l\'économiseur d\'écran.';

  @override
  String get settingScreensaverBrightnessEnabledTitle =>
      'Luminosité de l\'économiseur d\'écran';

  @override
  String get settingScreensaverBrightnessEnabledDescription =>
      'Utiliser une luminosité distincte pendant l\'affichage de l\'économiseur d\'écran.';

  @override
  String get settingScreensaverBrightnessLevelTitle => 'Niveau de luminosité';

  @override
  String get settingScreensaverBrightnessLevelDescription =>
      'S\'applique à tous les modes sauf Tamisé et Noir.';

  @override
  String get settingScreensaverNotificationBrightnessTitle =>
      'Éclaircir pour les notifications';

  @override
  String get settingScreensaverNotificationBrightnessDescription =>
      'Suspendre le tamisage de l\'économiseur d\'écran tant qu\'une notification est affichée.';

  @override
  String get settingScreensaverTouchBrightnessSecondsTitle =>
      'Éclaircir au toucher';

  @override
  String get settingScreensaverTouchBrightnessSecondsDescription =>
      'Suspendre le tamisage de l\'économiseur d\'écran pendant cette durée après un toucher qui ne le ferme pas. Réglez sur 0 pour désactiver.';

  @override
  String get settingScreensaverScreenOffMinutesTitle =>
      'Éteindre l\'écran après';

  @override
  String get settingScreensaverScreenOffMinutesDescription =>
      'Coupe l\'alimentation du panneau d\'affichage une fois l\'économiseur d\'écran actif depuis la durée définie. Réglez sur 0 pour garder l\'écran allumé indéfiniment. Nécessite l\'autorisation Administrateur de l\'appareil.';

  @override
  String get settingScreensaverScreenOffWakeToScreensaverTitle =>
      'Réveiller vers l\'économiseur d\'écran';

  @override
  String get settingScreensaverScreenOffWakeToScreensaverDescriptionSources =>
      'Choisissez ce qui ramène l\'économiseur d\'écran plutôt que le tableau de bord après l\'extinction de l\'écran. Le compte à rebours « Éteindre l\'écran après » repart de zéro.';

  @override
  String get screensaverWakeSourcesAll => 'Tout';

  @override
  String get screensaverWakeSourceMotion => 'Mouvement';

  @override
  String get screensaverWakeSourceFace => 'Visage';

  @override
  String get screensaverWakeSourceProximity => 'Proximité';

  @override
  String get screensaverWakeSourcePerson => 'Présence';

  @override
  String get screensaverWakeSourcePower => 'Bouton d\'alimentation';

  @override
  String get screensaverWakeSourceTouch => 'Toucher';

  @override
  String get screensaverWakeSourceTouchRequires =>
      'Nécessite à la fois « Éteindre l\'écran après » et « Utiliser un écran noir à la place ».';

  @override
  String get screensaverModeDim => 'Tamisé';

  @override
  String get screensaverModeBlack => 'Noir';

  @override
  String get screensaverModeClock => 'Horloge';

  @override
  String get screensaverModeMedia => 'Média Home Assistant';

  @override
  String get screensaverModeLocal => 'Média local';

  @override
  String get screensaverModeGallery => 'Galerie photo';

  @override
  String get screensaverModeImmich => 'Média Immich';

  @override
  String get screensaverModeWebsite => 'Site web';

  @override
  String get screensaverModeCamera => 'Flux de caméras';

  @override
  String get screensaverDimSection => 'Économiseur d\'écran tamisé';

  @override
  String get screensaverWarningTitle => 'ATTENTION : à lire attentivement !';

  @override
  String get screensaverScreenOffProceed => 'Éteindre l\'écran quand même';

  @override
  String get screensaverAdminMissing =>
      'Non accordée : l\'écran ne peut donc pas s\'éteindre.';

  @override
  String get screensaverAdminMissingRemote =>
      'Autorisation Administrateur de l\'appareil manquante';

  @override
  String get screensaverAdminMissingRemoteHelp =>
      'Sans elle, l\'écran ne peut pas être éteint. La boîte de dialogue d\'autorisation apparaît sur l\'écran de la tablette.';

  @override
  String get screensaverDimWarning =>
      'ATTENTION : « Tamisé » garde le tableau de bord visible : l\'optimisation « Suspendre le tableau de bord pendant l\'économiseur d\'écran » ne sera donc pas appliquée et le tableau de bord continuera d\'utiliser le CPU, le GPU et la batterie.';

  @override
  String get screensaverUnavailablePlugin =>
      'Économiseur d\'écran de plugin indisponible';

  @override
  String get screensaverScreenOffWarning =>
      'Une fois que l\'affichage s\'éteint réellement, la gestion de l\'alimentation propre à la tablette prend le relais, et de nombreux modèles Android se comportent alors mal : le Wi-Fi somnole ou se coupe, les entités Home Assistant deviennent indisponibles, l\'accès à la caméra peut être révoqué, et certains modèles arrêtent purement et simplement les applications en arrière-plan. Le comportement dépend du fabricant.\n\nL\'alternative fiable est l\'économiseur d\'écran Noir avec ce paramètre laissé à 0 : le panneau paraît tout aussi sombre, et l\'application garde le contrôle total.';

  @override
  String get settingScreensaverScreenOffBlackTitle =>
      'Utiliser un écran noir à la place';

  @override
  String get settingScreensaverScreenOffBlackDescription =>
      'Afficher un écran entièrement noir à luminosité nulle au lieu d\'éteindre l\'affichage. Masque les widgets et Lecture en cours. Aucune autorisation Administrateur de l\'appareil n\'est nécessaire.';

  @override
  String get screensaverModeDashboard => 'Tableau de bord Home Assistant';

  @override
  String get screensaverModeNativeDashboard => 'Tableau de bord natif';

  @override
  String get settingScreensaverNativeDashboardTitle => 'Tableau de bord natif';

  @override
  String get settingScreensaverNativeDashboardDescription =>
      'La vue du tableau de bord natif affichée par l\'économiseur d\'écran.';

  @override
  String get settingScreensaverNativeDashboardDoubleTapTitle =>
      'Double appui pour fermer';

  @override
  String get settingScreensaverNativeDashboardDoubleTapDescription =>
      'Les appuis simples interagissent avec le tableau de bord au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get screensaverNativeDashboardSection =>
      'Économiseur d\'écran tableau de bord natif';

  @override
  String get settingScreensaverDashboardViewTitle => 'Vue du tableau de bord';

  @override
  String get settingScreensaverDashboardViewDescription =>
      'La vue du tableau de bord Home Assistant affichée par l\'économiseur d\'écran.';

  @override
  String get settingScreensaverDashboardDoubleTapTitle =>
      'Double appui pour fermer';

  @override
  String get settingScreensaverDashboardDoubleTapDescription =>
      'Les appuis simples interagissent avec le tableau de bord au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get settingScreensaverDashboardKioskTitle =>
      'Remplacer le mode kiosque HA';

  @override
  String get settingScreensaverDashboardKioskDescription =>
      'Choisissez ce que l\'économiseur d\'écran masque, indépendamment du mode kiosque HA.';

  @override
  String get settingScreensaverDashboardHideHeaderTitle => 'Masquer l\'en-tête';

  @override
  String get settingScreensaverDashboardHideHeaderDescription =>
      'Masquer la barre d\'outils du tableau de bord et les onglets de vue sur l\'économiseur d\'écran.';

  @override
  String get settingScreensaverDashboardHideSidebarTitle =>
      'Masquer la barre latérale';

  @override
  String get settingScreensaverDashboardHideSidebarDescription =>
      'Masquer la barre de navigation latérale sur l\'économiseur d\'écran.';

  @override
  String get screensaverDashboardSection =>
      'Économiseur d\'écran tableau de bord Home Assistant';

  @override
  String get screensaverModeUrl => 'URL d\'image';

  @override
  String get screensaverCalendarSection => 'Économiseur d\'écran calendrier';

  @override
  String get settingScreensaverCalendarViewTitle => 'Vue du calendrier';

  @override
  String get settingScreensaverCalendarViewDescription =>
      'La vue du calendrier à l\'ouverture de l\'économiseur d\'écran.';

  @override
  String get settingScreensaverGlanceScaleTitle =>
      'Mise à l\'échelle de la ligne';

  @override
  String get settingScreensaverGlanceScaleDescription =>
      'Ajuste la taille de la ligne à votre écran.';

  @override
  String get settingScreensaverGlanceFontTitle => 'Famille de police';

  @override
  String get settingScreensaverGlanceFontDescription =>
      'La police avec laquelle la ligne est dessinée.';

  @override
  String get settingScreensaverGlanceFontWeightTitle => 'Graisse de police';

  @override
  String get settingScreensaverGlanceFontWeightDescription =>
      'Épaisseur du texte de la ligne. Par défaut, chaque ligne garde sa propre graisse : normale pour les noms, semi-grasse pour les valeurs.';

  @override
  String get settingScreensaverGlanceHideNamesTitle => 'Masquer les noms';

  @override
  String get settingScreensaverGlanceHideNamesDescription =>
      'Afficher uniquement l\'icône et la valeur, avec la valeur dessinée plus grande.';

  @override
  String get settingScreensaverGlanceBwIconsTitle => 'Icônes monochromes';

  @override
  String get settingScreensaverGlanceBwIconsDescription =>
      'Garder chaque icône dans un gris neutre au lieu de la couleur de son état.';

  @override
  String get settingScreensaverGlanceTextOnlyTitle => 'Style de texte flottant';

  @override
  String get settingScreensaverGlanceTextOnlyDescription =>
      'Afficher les entités sous forme de texte flottant au lieu de puces.';

  @override
  String get screensaverOverlayAppearance => 'Apparence';

  @override
  String get settingScreensaverGlanceEnabledTitle => 'En un coup d\'œil';

  @override
  String get settingScreensaverGlanceEnabledDescription =>
      'Afficher une ligne d\'états d\'entités Home Assistant sur l\'économiseur d\'écran.';

  @override
  String get settingScreensaverGlanceEntitiesTitle => 'Entités';

  @override
  String get settingScreensaverGlanceEntitiesDescription =>
      'Jusqu\'à quatre entités à afficher, chacune avec un nom personnalisé facultatif.';

  @override
  String get settingScreensaverGlanceNowPlayingTitle =>
      'Afficher sur Lecture en cours';

  @override
  String get settingScreensaverGlanceNowPlayingDescription =>
      'Afficher la ligne sur la vue plein écran Lecture en cours. Elle reste masquée pendant l\'affichage des paroles.';

  @override
  String get settingScreensaverGlanceHapticsTitle => 'Retour haptique';

  @override
  String get settingScreensaverGlanceHapticsDescription =>
      'Vibrer lors d\'un appui sur une entité qui a une action d\'appui. Nécessite un moteur de vibration.';

  @override
  String get settingScreensaverGlanceTapSoundDescription =>
      'Joue un son bref lors d\'un appui sur une entité qui a une action d\'appui.';

  @override
  String get settingScreensaverGlanceTapSoundVolumeDescription =>
      'Volume du son d\'appui, en part du volume multimédia.';

  @override
  String get settingScreensaverGlanceFaceWhoDescription =>
      'Avec Personnes choisies, les actions d\'appui ne s\'exécutent que lorsqu\'une des personnes choisies ci-dessous est reconnue au kiosque.';

  @override
  String get settingScreensaverGlanceFacePeopleDescription =>
      'Choisissez qui peut utiliser les actions d\'appui. Si personne n\'est choisi, toute personne reconnue le peut.';

  @override
  String get screensaverOverlayShowing => 'Affichées';

  @override
  String get screensaverOverlayNone => 'Aucune pour l\'instant';

  @override
  String get screensaverOverlayGlancePage => 'En un coup d\'œil';

  @override
  String get screensaverOverlayGlanceHint =>
      'Entités affichées par-dessus l\'économiseur d\'écran';

  @override
  String get glanceUnavailable => 'Indisponible';

  @override
  String get glanceUnknown => 'Inconnu';

  @override
  String get settingScreensaverImmichUrlTitle => 'Adresse du serveur';

  @override
  String get settingScreensaverImmichUrlDescription =>
      'L\'adresse de votre serveur Immich, avec son port.';

  @override
  String get settingScreensaverImmichApiKeyTitle => 'Clé API';

  @override
  String get settingScreensaverImmichApiKeyDescription =>
      'Créée dans Immich sous Paramètres du compte → Clés API.';

  @override
  String get screensaverMediaImmichPage => 'Économiseur d\'écran média Immich';

  @override
  String get screensaverMediaImmichHint =>
      'Serveur, média, diaporama, métadonnées, filtres';

  @override
  String get screensaverMediaServerConnection => 'Connexion au serveur';

  @override
  String get screensaverMediaValidateFailedLog =>
      'Échec de la validation. Consultez le journal de l\'application pour l\'appel en échec.';

  @override
  String get screensaverMediaValidateFailed => 'Échec de la validation.';

  @override
  String get screensaverMediaNoAnswer => 'L\'appareil n\'a pas répondu.';

  @override
  String get screensaverMediaAddressFirst =>
      'Saisissez d\'abord l\'adresse du serveur.';

  @override
  String get screensaverMediaKeyFirst => 'Saisissez d\'abord une clé API.';

  @override
  String get screensaverMediaBadAddress =>
      'L\'adresse du serveur n\'est pas une URL valide.';

  @override
  String get screensaverMediaKeyRejected => 'La clé API a été rejetée.';

  @override
  String screensaverMediaScopeMissing(String scope) {
    return 'Il manque à la clé API l\'autorisation $scope.';
  }

  @override
  String screensaverMediaPermissionMissing(String error) {
    return 'Il manque une autorisation à la clé API : $error';
  }

  @override
  String screensaverMediaServerError(String status, String error) {
    return 'Le serveur a répondu $status : $error';
  }

  @override
  String screensaverMediaUnreachable(String url) {
    return 'Impossible de joindre $url.';
  }

  @override
  String screensaverMediaTalkError(String error) {
    return 'Impossible de communiquer avec le serveur : $error';
  }

  @override
  String get settingScreensaverImmichPeopleTitle => 'Personnes';

  @override
  String get settingScreensaverImmichPeopleDescription =>
      'Afficher uniquement les médias avec l\'une de ces personnes.';

  @override
  String get settingScreensaverImmichExcludePeopleTitle =>
      'Exclure des personnes';

  @override
  String get settingScreensaverImmichExcludePeopleDescription =>
      'Ignorer les médias avec l\'une de ces personnes.';

  @override
  String get settingScreensaverImmichTagsTitle => 'Étiquettes';

  @override
  String get settingScreensaverImmichTagsDescription =>
      'Afficher uniquement les médias portant l\'une de ces étiquettes.';

  @override
  String get settingScreensaverImmichExcludeTagsTitle =>
      'Exclure des étiquettes';

  @override
  String get settingScreensaverImmichExcludeTagsDescription =>
      'Ignorer les médias portant l\'une de ces étiquettes.';

  @override
  String get settingScreensaverImmichFavoritesOnlyTitle => 'Favoris uniquement';

  @override
  String get settingScreensaverImmichFavoritesOnlyDescription =>
      'Afficher uniquement les médias marqués comme favoris.';

  @override
  String get settingScreensaverImmichTakenWithinTitle =>
      'Période de prise de vue';

  @override
  String get settingScreensaverImmichTakenWithinDescription =>
      'N\'afficher que les médias pris dans cette période.';

  @override
  String get settingScreensaverImmichTakenFromTitle => 'Du';

  @override
  String get settingScreensaverImmichTakenFromDescription =>
      'Ignorer les médias pris avant cette date.';

  @override
  String get settingScreensaverImmichTakenToTitle => 'Au';

  @override
  String get settingScreensaverImmichTakenToDescription =>
      'Ignorer les médias pris après cette date. Le jour lui-même est inclus.';

  @override
  String get screensaverMediaFilters => 'Filtres';

  @override
  String get screensaverMediaAnyone => 'N\'importe qui';

  @override
  String get screensaverMediaAnyoneDevice => 'N\'importe qui.';

  @override
  String get screensaverMediaNoOne => 'Personne';

  @override
  String get screensaverMediaNoOneDevice => 'Personne.';

  @override
  String get screensaverMediaAny => 'N\'importe laquelle';

  @override
  String get screensaverMediaAnyDevice => 'N\'importe laquelle.';

  @override
  String get screensaverMediaNoTagsChosen => 'Aucune étiquette';

  @override
  String get screensaverMediaNoTagsChosenDevice => 'Aucune étiquette.';

  @override
  String get screensaverMediaNoPeople =>
      'Aucune personne nommée pour l\'instant. Nommez-les d\'abord dans Immich.';

  @override
  String get screensaverMediaNoTags =>
      'Aucune étiquette pour l\'instant. Créez-les d\'abord dans Immich.';

  @override
  String get screensaverMediaPeopleFailed =>
      'Impossible de lister les personnes';

  @override
  String get screensaverMediaTagsFailed =>
      'Impossible de lister les étiquettes';

  @override
  String get screensaverMediaHidden => 'Masqué';

  @override
  String get screensaverMediaAnyTime => 'N\'importe quand';

  @override
  String get screensaverMediaPastMonth => 'Dernier mois';

  @override
  String get screensaverMediaPast3Months => '3 derniers mois';

  @override
  String get screensaverMediaPastYear => 'Dernière année';

  @override
  String get screensaverMediaPast2Years => '2 dernières années';

  @override
  String get screensaverMediaPast5Years => '5 dernières années';

  @override
  String get screensaverMediaPast10Years => '10 dernières années';

  @override
  String get screensaverMediaSince => 'Depuis';

  @override
  String get screensaverMediaTimeframe => 'Période';

  @override
  String get screensaverMediaToday => 'Aujourd\'hui';

  @override
  String get screensaverMediaDateFormat => 'Utilisez AAAA-MM-JJ.';

  @override
  String get screensaverMediaNotDate => 'Ce n\'est pas une date.';

  @override
  String get settingScreensaverImmichMetadataTitle =>
      'Afficher les métadonnées';

  @override
  String get settingScreensaverImmichMetadataDescription =>
      'Album, date, appareil photo et lieu par-dessus le média.';

  @override
  String get settingScreensaverImmichMetadataAlbumTitle => 'Nom de l\'album';

  @override
  String get settingScreensaverImmichMetadataAlbumDescription =>
      'Afficher de quel album provient la photo.';

  @override
  String get settingScreensaverImmichMetadataDateTitle =>
      'Date de prise de vue';

  @override
  String get settingScreensaverImmichMetadataDateDescription =>
      'Afficher la date de prise de vue de la photo.';

  @override
  String get settingScreensaverImmichMetadataCameraTitle =>
      'Détails de l\'appareil photo';

  @override
  String get settingScreensaverImmichMetadataCameraDescription =>
      'Afficher la focale, l\'ouverture et la sensibilité ISO.';

  @override
  String get settingScreensaverImmichMetadataLocationTitle => 'Lieu';

  @override
  String get settingScreensaverImmichMetadataLocationDescription =>
      'Afficher l\'endroit où la photo a été prise.';

  @override
  String get settingScreensaverImmichMetadataDescriptionTitle => 'Description';

  @override
  String get settingScreensaverImmichMetadataDescriptionDescription =>
      'Afficher la description de la photo en bas de l\'écran.';

  @override
  String get settingScreensaverImmichMetadataPositionTitle =>
      'Position des métadonnées';

  @override
  String get settingScreensaverImmichMetadataPositionDescription =>
      'Dans quel coin les détails apparaissent.';

  @override
  String get settingScreensaverImmichMetadataTextShadowTitle =>
      'Ombre portée du texte';

  @override
  String get settingScreensaverImmichMetadataTextShadowDescription =>
      'Ajouter une ombre portée au texte des métadonnées pour la lisibilité sur les photos.';

  @override
  String get settingScreensaverImmichMetadataScaleTitle =>
      'Mise à l\'échelle du texte';

  @override
  String get settingScreensaverImmichMetadataScaleDescription =>
      'Ajuste la taille des détails de la photo à votre écran.';

  @override
  String get settingScreensaverImmichVignetteStrengthTitle =>
      'Intensité du vignettage';

  @override
  String get settingScreensaverImmichVignetteStrengthDescription =>
      'Opacité de l\'ombrage sombre derrière les détails, pour la lisibilité sur les photos claires. 0 le désactive.';

  @override
  String get screensaverMediaMetadata => 'Métadonnées';

  @override
  String get screensaverMediaTopLeft => 'En haut à gauche';

  @override
  String get screensaverMediaTopRight => 'En haut à droite';

  @override
  String get screensaverMediaBottomLeft => 'En bas à gauche';

  @override
  String get screensaverMediaBottomRight => 'En bas à droite';

  @override
  String get settingScreensaverImmichIntervalTitle => 'Secondes par image';

  @override
  String get settingScreensaverImmichShuffleTitle => 'Aléatoire';

  @override
  String get settingScreensaverImmichShuffleDescription =>
      'Parcourir le média dans un ordre aléatoire.';

  @override
  String get settingScreensaverImmichTransitionTitle => 'Transition';

  @override
  String get settingScreensaverImmichTransitionDescription =>
      'Comment un élément cède la place au suivant.';

  @override
  String get settingScreensaverImmichFillTitle => 'Remplir l\'écran';

  @override
  String get settingScreensaverImmichFillDescription =>
      '« Désactivé » garde la photo entière entre des bandes noires. « Intelligent » agrandit les photos dont la forme est proche de celle de l\'écran et encadre les autres sur un arrière-plan flouté. « Toujours » agrandit chaque photo en coupant ce qui dépasse.';

  @override
  String get settingScreensaverImmichCropFacesTitle =>
      'Recadrer autour des visages';

  @override
  String get settingScreensaverImmichCropFacesDescription =>
      'Les photos recadrées pour remplir l\'écran gardent en vue les visages détectés par Immich. Nécessite l\'autorisation face.read.';

  @override
  String get settingScreensaverImmichCropVideosTitle => 'Recadrer les vidéos';

  @override
  String get settingScreensaverImmichCropVideosDescription =>
      'Les vidéos sont recadrées pour remplir l\'écran comme les photos. Désactivez pour afficher chaque vidéo en entier.';

  @override
  String get settingScreensaverImmichPairPortraitTitle =>
      'Associer les photos portrait';

  @override
  String get settingScreensaverImmichPairPortraitDescription =>
      'Afficher deux photos portrait côte à côte pour qu\'elles remplissent l\'écran.';

  @override
  String get settingScreensaverImmichPairLandscapeTitle =>
      'Associer les photos paysage';

  @override
  String get settingScreensaverImmichPairLandscapeDescription =>
      'Afficher deux photos paysage l\'une au-dessus de l\'autre pour qu\'elles remplissent un écran en portrait.';

  @override
  String get settingScreensaverImmichEdgeTapsTitle =>
      'Appuyer sur les bords pour changer de diapositive';

  @override
  String get settingScreensaverImmichEdgeTapsDescription =>
      'Un appui sur le cinquième gauche ou droit de l\'écran affiche la diapositive précédente ou suivante au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get settingScreensaverImmichDoubleTapTitle =>
      'Double appui pour fermer';

  @override
  String get settingScreensaverImmichDoubleTapDescription =>
      'Un appui simple ne fait rien et un double appui ferme l\'économiseur d\'écran.';

  @override
  String get settingScreensaverImmichProgressBarTitle =>
      'Afficher la barre de progression';

  @override
  String get settingScreensaverImmichProgressBarDescription =>
      'Une fine barre indique le temps restant avant la diapositive suivante.';

  @override
  String get settingScreensaverImmichProgressBarPositionTitle =>
      'Position de la barre de progression';

  @override
  String get settingScreensaverImmichProgressBarPositionDescription =>
      'Le bord de l\'écran le long duquel s\'affiche la barre de progression.';

  @override
  String get screensaverImmichProgressBarTop => 'En haut';

  @override
  String get screensaverImmichProgressBarBottom => 'En bas';

  @override
  String get settingScreensaverImmichProgressBarColorTitle =>
      'Couleur de la barre de progression';

  @override
  String get settingScreensaverImmichProgressBarColorDescription =>
      'La couleur de la barre de progression.';

  @override
  String get settingScreensaverImmichProgressBarTransparencyTitle =>
      'Transparence de la barre de progression';

  @override
  String get settingScreensaverImmichProgressBarTransparencyDescription =>
      'La part de la photo visible à travers la barre de progression.';

  @override
  String get screensaverMediaSlideshow => 'Diaporama';

  @override
  String get settingScreensaverImmichAlbumTitle => 'Source multimédia';

  @override
  String get settingScreensaverImmichAlbumDescription =>
      'Toute la bibliothèque, ou les albums que vous choisissez.';

  @override
  String get settingScreensaverImmichPhotosOnlyTitle => 'Photos uniquement';

  @override
  String get settingScreensaverImmichPhotosOnlyDescription =>
      'Ignorer les vidéos dans le diaporama.';

  @override
  String get settingScreensaverImmichCacheTitle =>
      'Mettre le média en cache localement';

  @override
  String get settingScreensaverImmichCacheDescription =>
      'Conserver des copies sur l\'appareil pour un chargement instantané des images.';

  @override
  String get settingScreensaverImmichCacheMaxTitle =>
      'Taille du cache (éléments)';

  @override
  String get settingScreensaverImmichCacheMaxDescription =>
      'Les éléments les plus anciens sont supprimés une fois le cache plein.';

  @override
  String get screensaverMediaAll => 'Tous les médias';

  @override
  String get screensaverMediaAllDevice => 'Tous les médias.';

  @override
  String get screensaverMediaNoAlbums =>
      'Aucun album pour l\'instant. Créez-en d\'abord un dans Immich.';

  @override
  String get screensaverMediaAlbumsFailed => 'Impossible de lister les albums';

  @override
  String screensaverMediaListError(String error) {
    return 'Impossible de les lister : $error';
  }

  @override
  String get screensaverMediaListingFailed =>
      'échec de la récupération de la liste';

  @override
  String screensaverMediaItems(String count) {
    return '$count éléments';
  }

  @override
  String screensaverMediaCached(String count, String size) {
    return '$count en cache, $size';
  }

  @override
  String get settingScreensaverCameraViewsTitle => 'Vues caméra';

  @override
  String get settingScreensaverCameraViewsDescription =>
      'Les vues caméra que l\'économiseur d\'écran affiche, dans cet ordre.';

  @override
  String get settingScreensaverCameraViewSecondsTitle =>
      'Secondes par vue caméra';

  @override
  String get settingScreensaverCameraViewSecondsDescription =>
      'Durée d\'affichage de chaque vue avant la suivante. Avec une seule vue sélectionnée, il n\'y a pas de rotation.';

  @override
  String get settingScreensaverCameraMuteTitle =>
      'Couper le son sur toutes les vues';

  @override
  String get settingScreensaverCameraMuteDescription =>
      'Garde toutes les vues silencieuses, même une seule caméra.';

  @override
  String get screensaverMediaCameraPage =>
      'Économiseur d\'écran flux de caméras';

  @override
  String get screensaverMediaCameraHint =>
      'Vues à afficher, secondes par vue, son';

  @override
  String get screensaverMediaNoCameras =>
      'Aucune vue caméra n\'a de caméras pour l\'instant. Ajoutez-en une dans Flux de caméras.';

  @override
  String get screensaverMediaNoCamerasRemote =>
      'Aucune vue caméra n\'a de caméras pour l\'instant';

  @override
  String get screensaverMediaAddCameras =>
      'Ajoutez-en une dans Flux de caméras.';

  @override
  String get screensaverMediaNoViews =>
      'Aucune pour l\'instant. Choisissez les vues que l\'économiseur d\'écran doit faire défiler.';

  @override
  String get screensaverMediaRotation =>
      'Dans la rotation (glisser pour réorganiser)';

  @override
  String get screensaverMediaAvailable => 'Disponible';

  @override
  String screensaverMediaOneCamera(String count) {
    return '$count caméra';
  }

  @override
  String screensaverMediaCameras(String count) {
    return '$count caméras';
  }

  @override
  String screensaverMediaPosition(String index, String cameras) {
    return 'Position $index · $cameras';
  }

  @override
  String get screensaverMediaTransitionNone => 'Aucune';

  @override
  String get screensaverMediaTransitionFade => 'Fondu enchaîné';

  @override
  String get screensaverMediaTransitionSlide => 'Glissement';

  @override
  String get screensaverMediaTransitionZoom => 'Zoom';

  @override
  String get screensaverMediaTransitionKenBurns => 'Ken Burns';

  @override
  String get screensaverMediaTransitionRandom => 'Aléatoire';

  @override
  String get screensaverMediaFillOff => 'Désactivé';

  @override
  String get screensaverMediaFillSmart => 'Intelligent';

  @override
  String get screensaverMediaFillAlways => 'Toujours';

  @override
  String get settingScreensaverVideoLengthTitle => 'Durée des vidéos';

  @override
  String get settingScreensaverVideoLengthDescription =>
      'Durée de lecture de chaque vidéo avant la suivante.';

  @override
  String get screensaverMediaVideoLengthFull => 'Vidéo entière';

  @override
  String get screensaverMediaVideoLengthInterval => 'Comme les photos';

  @override
  String get screensaverMediaVideoLength15 => 'Jusqu\'à 15 secondes';

  @override
  String get screensaverMediaVideoLength30 => 'Jusqu\'à 30 secondes';

  @override
  String get screensaverMediaVideoLength60 => 'Jusqu\'à 1 minute';

  @override
  String get screensaverMediaVideoLength120 => 'Jusqu\'à 2 minutes';

  @override
  String get screensaverMediaVideoLength300 => 'Jusqu\'à 5 minutes';

  @override
  String get settingScreensaverImageIntervalDescription =>
      'Durée d\'affichage de chaque image avant la suivante.';

  @override
  String get settingScreensaverPhotoIntervalDescription =>
      'Durée d\'affichage de chaque photo avant la suivante.';

  @override
  String get settingScreensaverGalleryItemsTitle => 'Photos';

  @override
  String get settingScreensaverGalleryItemsDescription =>
      'Les photos et vidéos que cet économiseur d\'écran fait défiler. Choisies depuis la galerie de l\'appareil ; une nouvelle sélection remplace la précédente.';

  @override
  String get settingScreensaverGalleryIntervalTitle => 'Secondes par photo';

  @override
  String get settingScreensaverGalleryShuffleTitle => 'Aléatoire';

  @override
  String get settingScreensaverGalleryShuffleDescription =>
      'Parcourir la sélection dans un ordre aléatoire.';

  @override
  String get settingScreensaverGalleryTransitionTitle => 'Transition';

  @override
  String get settingScreensaverGalleryTransitionDescription =>
      'Comment une photo cède la place à la suivante.';

  @override
  String get settingScreensaverGalleryFillTitle => 'Remplir l\'écran';

  @override
  String get settingScreensaverGalleryFillDescription =>
      '« Désactivé » garde la photo entière entre des bandes noires. « Intelligent » agrandit les photos dont la forme est proche de celle de l\'écran et encadre les autres sur un arrière-plan flouté. « Toujours » agrandit chaque photo en coupant ce qui dépasse.';

  @override
  String get settingScreensaverGalleryEdgeTapsTitle =>
      'Appuyer sur les bords pour changer de diapositive';

  @override
  String get settingScreensaverGalleryEdgeTapsDescription =>
      'Un appui sur le cinquième gauche ou droit de l\'écran affiche la diapositive précédente ou suivante au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get screensaverMediaGalleryPage =>
      'Économiseur d\'écran galerie photo';

  @override
  String get screensaverMediaGalleryHint =>
      'Photos, cadence, aléatoire, transition';

  @override
  String get screensaverMediaLoadingPhotos => 'Chargement des photos...';

  @override
  String screensaverMediaCopying(String index, String total) {
    return 'Copie de la photo $index sur $total...';
  }

  @override
  String get screensaverMediaCopyFailed => 'Impossible de copier les photos';

  @override
  String get screensaverMediaSmallerSelection =>
      'Essayez une sélection plus réduite.';

  @override
  String get screensaverMediaNoPhotos => 'Aucune photo sélectionnée';

  @override
  String screensaverMediaSelected(String count) {
    return 'Sélection : $count';
  }

  @override
  String get screensaverMediaPickOnDevice =>
      'Aucune sélection. Choisissez sur l\'appareil.';

  @override
  String get settingScreensaverMediaIdTitle => 'Source multimédia';

  @override
  String get settingScreensaverMediaIdDescription =>
      'Un média, un dossier ou une caméra de Home Assistant. Utilisez Parcourir pour en choisir un.';

  @override
  String get settingScreensaverMediaIntervalTitle => 'Secondes par image';

  @override
  String get settingScreensaverMediaShuffleTitle => 'Aléatoire';

  @override
  String get settingScreensaverMediaShuffleDescription =>
      'Lire un dossier dans un ordre aléatoire.';

  @override
  String get settingScreensaverMediaRecursiveTitle =>
      'Inclure les sous-dossiers';

  @override
  String get settingScreensaverMediaRecursiveDescription =>
      'Inclure le contenu des sous-dossiers lorsqu\'un dossier est choisi.';

  @override
  String get settingScreensaverMediaTransitionTitle => 'Transition';

  @override
  String get settingScreensaverMediaTransitionDescription =>
      'Comment un élément cède la place au suivant.';

  @override
  String get settingScreensaverMediaFillTitle => 'Remplir l\'écran';

  @override
  String get settingScreensaverMediaFillDescription =>
      '« Désactivé » garde la photo entière entre des bandes noires. « Intelligent » agrandit les photos dont la forme est proche de celle de l\'écran et encadre les autres sur un arrière-plan flouté. « Toujours » agrandit chaque photo en coupant ce qui dépasse.';

  @override
  String get settingScreensaverMediaEdgeTapsTitle =>
      'Appuyer sur les bords pour changer de diapositive';

  @override
  String get settingScreensaverMediaEdgeTapsDescription =>
      'Un appui sur le cinquième gauche ou droit de l\'écran affiche la diapositive précédente ou suivante au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get settingScreensaverMediaMetadataTitle => 'Afficher les métadonnées';

  @override
  String get settingScreensaverMediaMetadataDescription =>
      'Date et détails de l\'appareil photo par-dessus la photo.';

  @override
  String get settingScreensaverMediaMetadataDateTitle => 'Date de prise de vue';

  @override
  String get settingScreensaverMediaMetadataDateDescription =>
      'Afficher la date de prise de vue de la photo.';

  @override
  String get settingScreensaverMediaMetadataCameraTitle =>
      'Détails de l\'appareil photo';

  @override
  String get settingScreensaverMediaMetadataCameraDescription =>
      'Afficher la focale, l\'ouverture et la sensibilité ISO.';

  @override
  String get settingScreensaverMediaMetadataPositionTitle =>
      'Position des métadonnées';

  @override
  String get settingScreensaverMediaMetadataPositionDescription =>
      'Dans quel coin les détails apparaissent.';

  @override
  String get settingScreensaverMediaMetadataTextShadowTitle =>
      'Ombre portée du texte';

  @override
  String get settingScreensaverMediaMetadataTextShadowDescription =>
      'Ajouter une ombre portée au texte des métadonnées pour la lisibilité sur les photos.';

  @override
  String get settingScreensaverMediaMetadataScaleTitle =>
      'Mise à l\'échelle du texte';

  @override
  String get settingScreensaverMediaMetadataScaleDescription =>
      'Ajuste la taille des détails de la photo à votre écran.';

  @override
  String get settingScreensaverMediaVignetteStrengthTitle =>
      'Intensité du vignettage';

  @override
  String get settingScreensaverMediaVignetteStrengthDescription =>
      'Opacité de l\'ombrage sombre derrière les détails, pour la lisibilité sur les photos claires. 0 le désactive.';

  @override
  String get screensaverMediaHaMetadata =>
      'Métadonnées du média Home Assistant';

  @override
  String get screensaverMediaHaPage =>
      'Économiseur d\'écran média Home Assistant';

  @override
  String get screensaverMediaHaPageHint =>
      'Source multimédia, cadence, aléatoire, remplissage, métadonnées';

  @override
  String get screensaverMediaChoose => 'Choisir un média';

  @override
  String get screensaverMediaRoot => 'Média';

  @override
  String get screensaverMediaHaUnavailable =>
      'Impossible de joindre Home Assistant, ou le jeton est manquant.';

  @override
  String get screensaverMediaEmpty => 'Aucun contenu ici.';

  @override
  String get screensaverMediaUseFolder => 'Utiliser ce dossier';

  @override
  String get screensaverMediaFolder => 'dossier';

  @override
  String get screensaverMediaCamera => 'caméra';

  @override
  String get screensaverMediaItem => 'élément';

  @override
  String get screensaverMediaBrowseFailed => 'échec de l\'exploration';

  @override
  String screensaverMediaBrowseError(String error) {
    return 'Impossible de parcourir : $error';
  }

  @override
  String get screensaverMediaNotSet => 'Non défini';

  @override
  String get settingScreensaverLocalFolderTitle => 'Dossier local';

  @override
  String get settingScreensaverLocalFolderDescription =>
      'Dossier sur cet appareil dont l\'économiseur d\'écran fait défiler les photos et vidéos. Choisi sur l\'appareil ; le chemin peut aussi être saisi ici à distance.';

  @override
  String get settingScreensaverLocalIntervalTitle => 'Secondes par photo';

  @override
  String get settingScreensaverLocalShuffleTitle => 'Aléatoire';

  @override
  String get settingScreensaverLocalShuffleDescription =>
      'Parcourir le dossier dans un ordre aléatoire plutôt que par nom.';

  @override
  String get settingScreensaverLocalRecursiveTitle =>
      'Inclure les sous-dossiers';

  @override
  String get settingScreensaverLocalRecursiveDescription =>
      'Parcourir aussi les photos et vidéos des sous-dossiers.';

  @override
  String get settingScreensaverLocalTransitionTitle => 'Transition';

  @override
  String get settingScreensaverLocalTransitionDescription =>
      'Comment une photo cède la place à la suivante.';

  @override
  String get settingScreensaverLocalFillTitle => 'Remplir l\'écran';

  @override
  String get settingScreensaverLocalFillDescription =>
      '« Désactivé » garde la photo entière entre des bandes noires. « Intelligent » agrandit les photos dont la forme est proche de celle de l\'écran et encadre les autres sur un arrière-plan flouté. « Toujours » agrandit chaque photo en coupant ce qui dépasse.';

  @override
  String get settingScreensaverLocalEdgeTapsTitle =>
      'Appuyer sur les bords pour changer de diapositive';

  @override
  String get settingScreensaverLocalEdgeTapsDescription =>
      'Un appui sur le cinquième gauche ou droit de l\'écran affiche la diapositive précédente ou suivante au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get settingScreensaverLocalMetadataTitle => 'Afficher les métadonnées';

  @override
  String get settingScreensaverLocalMetadataDescription =>
      'Date et détails de l\'appareil photo par-dessus la photo.';

  @override
  String get settingScreensaverLocalMetadataDateTitle => 'Date de prise de vue';

  @override
  String get settingScreensaverLocalMetadataDateDescription =>
      'Afficher la date de prise de vue de la photo.';

  @override
  String get settingScreensaverLocalMetadataCameraTitle =>
      'Détails de l\'appareil photo';

  @override
  String get settingScreensaverLocalMetadataCameraDescription =>
      'Afficher la focale, l\'ouverture et la sensibilité ISO.';

  @override
  String get settingScreensaverLocalMetadataPositionTitle =>
      'Position des métadonnées';

  @override
  String get settingScreensaverLocalMetadataPositionDescription =>
      'Dans quel coin les détails apparaissent.';

  @override
  String get settingScreensaverLocalMetadataTextShadowTitle =>
      'Ombre portée du texte';

  @override
  String get settingScreensaverLocalMetadataTextShadowDescription =>
      'Ajouter une ombre portée au texte des métadonnées pour la lisibilité sur les photos.';

  @override
  String get settingScreensaverLocalMetadataScaleTitle =>
      'Mise à l\'échelle du texte';

  @override
  String get settingScreensaverLocalMetadataScaleDescription =>
      'Ajuste la taille des détails de la photo à votre écran.';

  @override
  String get settingScreensaverLocalVignetteStrengthTitle =>
      'Intensité du vignettage';

  @override
  String get settingScreensaverLocalVignetteStrengthDescription =>
      'Opacité de l\'ombrage sombre derrière les détails, pour la lisibilité sur les photos claires. 0 le désactive.';

  @override
  String get screensaverMediaLocalMetadata => 'Métadonnées du média local';

  @override
  String get screensaverMediaLocalPage => 'Économiseur d\'écran média local';

  @override
  String get screensaverMediaLocalPageHint =>
      'Dossier, cadence, aléatoire, transition, métadonnées';

  @override
  String get settingScreensaverUrlImageDescription =>
      'Adresse d\'une image que l\'appareil récupère à nouveau pour chaque diapositive.';

  @override
  String get settingScreensaverUrlIntervalDescription =>
      'Durée d\'affichage de chaque photo avant la récupération suivante.';

  @override
  String get screensaverMediaUrlPage => 'Économiseur d\'écran URL d\'image';

  @override
  String get screensaverMediaUrlPageHint =>
      'URL, cadence, transition, métadonnées';

  @override
  String get screensaverMediaUrlMetadata => 'Métadonnées de l\'URL d\'image';

  @override
  String get settingScreensaverDismissOnMotionTitle => 'Fermer sur mouvement';

  @override
  String get settingScreensaverDismissOnMotionDescription =>
      'Surveiller la caméra tant que l\'économiseur d\'écran est actif et réveiller l\'écran quand quelqu\'un s\'approche. La caméra ne fonctionne que pendant l\'économiseur d\'écran.';

  @override
  String get settingScreensaverDismissOnMotionScreenOffOnlyTitle =>
      'Uniquement quand l\'écran est éteint';

  @override
  String get settingScreensaverDismissOnMotionScreenOffOnlyDescription =>
      'Garder l\'économiseur d\'écran visible quand un mouvement est détecté alors que l\'écran est allumé. Une fois l\'écran éteint, la détection réveille le tableau de bord. Toucher l\'écran ferme toujours l\'économiseur d\'écran.';

  @override
  String get settingScreensaverPostponeOnMotionTitle =>
      'Reporter l\'économiseur d\'écran sur mouvement';

  @override
  String get settingScreensaverPostponeOnMotionDescription =>
      'Retarder l\'activation de l\'économiseur d\'écran quand un mouvement est détecté. ATTENTION : garde la caméra en fonctionnement en permanence.';

  @override
  String get screensaverDetectionMotionPage => 'Détection de mouvement';

  @override
  String get screensaverDetectionMotionHint =>
      'Fermer ou reporter l\'économiseur d\'écran sur mouvement';

  @override
  String get screensaverDetectionMotionTuning =>
      'La détection de mouvement se règle dans les paramètres de la Caméra.';

  @override
  String get settingMotionUseEntityTitle =>
      'Utiliser une entité Home Assistant';

  @override
  String get settingMotionUseEntityDescription =>
      'Détecter le mouvement avec un capteur Home Assistant au lieu de la caméra.';

  @override
  String get settingMotionEntityTitle => 'Entité du capteur de mouvement';

  @override
  String get settingMotionEntityDescription =>
      'Le capteur d\'occupation, de mouvement ou de présence Home Assistant à suivre.';

  @override
  String get screensaverDetectionExternalMotionHeading =>
      'Capteur de mouvement externe';

  @override
  String get settingScreensaverDismissOnPersonTitle => 'Fermer sur présence';

  @override
  String get settingScreensaverDismissOnPersonDescription =>
      'Lire le capteur de présence de l\'appareil tant que l\'économiseur d\'écran est actif et réveiller l\'écran quand quelqu\'un se trouve devant. Nécessite l\'autorisation d\'accès aux journaux ci-dessous.';

  @override
  String get settingScreensaverDismissOnPersonScreenOffOnlyTitle =>
      'Uniquement quand l\'écran est éteint';

  @override
  String get settingScreensaverDismissOnPersonScreenOffOnlyDescription =>
      'Garder l\'économiseur d\'écran visible quand quelqu\'un arrive alors que l\'écran est allumé. Une fois l\'écran éteint, la détection réveille le tableau de bord. Toucher l\'écran ferme toujours l\'économiseur d\'écran.';

  @override
  String get settingScreensaverPostponeOnPersonTitle =>
      'Reporter l\'économiseur d\'écran sur présence';

  @override
  String get settingScreensaverPostponeOnPersonDescription =>
      'Retarder l\'activation de l\'économiseur d\'écran tant que quelqu\'un se trouve devant l\'appareil.';

  @override
  String get screensaverDetectionPersonPage => 'Détection de présence';

  @override
  String get screensaverDetectionPersonHint =>
      'Fermer ou reporter l\'économiseur d\'écran via le capteur de présence de l\'appareil';

  @override
  String get screensaverDetectionOccupancy => 'Occupation';

  @override
  String get screensaverDetectionStatusUnavailable => 'État indisponible.';

  @override
  String get screensaverDetectionOff => 'Désactivé.';

  @override
  String get screensaverDetectionStarting => 'Démarrage...';

  @override
  String get screensaverDetectionWaiting =>
      'En attente du premier signal. Le capteur transmet une mesure toutes les 30 secondes tant que quelqu\'un est visible.';

  @override
  String screensaverDetectionLastHeartbeat(String ago) {
    return 'Dernier signal $ago.';
  }

  @override
  String screensaverDetectionSecondsAgo(String count) {
    return 'il y a $count s';
  }

  @override
  String screensaverDetectionMinutesAgo(String count) {
    return 'il y a $count min';
  }

  @override
  String screensaverDetectionHoursAgo(String count) {
    return 'il y a $count h';
  }

  @override
  String get screensaverDetectionDetected => 'Détecté';

  @override
  String get screensaverDetectionClear => 'Libre';

  @override
  String get screensaverDetectionPermissions =>
      'Autorisations système requises';

  @override
  String get screensaverDetectionLogAccess => 'Accès aux journaux';

  @override
  String get screensaverDetectionChecking => 'Vérification...';

  @override
  String get screensaverDetectionReadable =>
      'Le capteur de présence de l\'appareil peut être lu.';

  @override
  String get screensaverDetectionRestartRequired =>
      'Accordée. Redémarrez Kiosk Satellite pour l\'appliquer.';

  @override
  String get screensaverDetectionGrantHelp =>
      'Cette autorisation ne peut être accordée que via ADB. La documentation Meta Portal contient la commande complète. Redémarrez Kiosk Satellite ensuite.';

  @override
  String get screensaverDetectionGrantRemoteHelp =>
      'Cette autorisation ne peut être accordée que via ADB. Voici la commande complète, prête à être copiée. Redémarrez Kiosk Satellite ensuite.';

  @override
  String get screensaverDetectionGranted => 'Accordée';

  @override
  String get screensaverDetectionMissing => 'Manquante';

  @override
  String get screensaverDetectionRestart => 'Redémarrer';

  @override
  String get screensaverDetectionRestartRemote => 'Redémarrer sur l\'appareil';

  @override
  String get screensaverDetectionLogRestart =>
      'L\'accès aux journaux est accordé mais prend effet au redémarrage de Kiosk Satellite.';

  @override
  String get screensaverDetectionLogMissing =>
      'Accès aux journaux non accordé.';

  @override
  String get settingScreensaverDismissOnProximityTitle =>
      'Fermer sur proximité';

  @override
  String get settingScreensaverDismissOnProximityDescription =>
      'Surveiller le capteur de proximité tant que l\'économiseur d\'écran est actif et réveiller l\'écran quand quelque chose s\'approche de l\'appareil. Un appareil équipé uniquement de capteurs conçus pour les appels (« palm », « touch ») ne fonctionnera pas.';

  @override
  String get settingScreensaverDismissOnProximityScreenOffOnlyTitle =>
      'Uniquement quand l\'écran est éteint';

  @override
  String get settingScreensaverDismissOnProximityScreenOffOnlyDescription =>
      'Garder l\'économiseur d\'écran visible quand quelque chose s\'approche alors que l\'écran est allumé. Une fois l\'écran éteint, la détection réveille le tableau de bord. Toucher l\'écran ferme toujours l\'économiseur d\'écran.';

  @override
  String get settingScreensaverPostponeOnProximityTitle =>
      'Reporter l\'économiseur d\'écran sur proximité';

  @override
  String get settingScreensaverPostponeOnProximityDescription =>
      'Retarder l\'activation de l\'économiseur d\'écran tant que quelque chose est proche du capteur.';

  @override
  String get screensaverDetectionProximityPage => 'Détection de proximité';

  @override
  String get screensaverDetectionProximityHint =>
      'Fermer ou reporter l\'économiseur d\'écran via le capteur de proximité';

  @override
  String get screensaverDetectionNoProximity =>
      'Non disponible sur cet appareil : il n\'a pas de capteur de proximité.';

  @override
  String get screensaverDetectionSensor => 'Capteur';

  @override
  String get screensaverDetectionSensorHelp =>
      'Ce que l\'appareil indique comme capteur de proximité. Un capteur conçu pour les appels nommé « palm » ou « touch » ne fonctionnera pas.';

  @override
  String get settingScreensaverScheduleEnabledTitle =>
      'Activer les économiseurs d\'écran programmés';

  @override
  String get settingScreensaverScheduleEnabledDescription =>
      'Changer d\'économiseur d\'écran à des heures précises de la journée.';

  @override
  String get settingScreensaverScheduleTitle => 'Horaires';

  @override
  String get settingScreensaverScheduleDescription =>
      'Chaque horaire change l\'économiseur d\'écran à partir de ce moment.';

  @override
  String get screensaverScheduleSection => 'Économiseurs d\'écran programmés';

  @override
  String get screensaverTime => 'Heure';

  @override
  String get screensaverAddTime => 'Ajouter un horaire';

  @override
  String get screensaverRemoveTime => 'Supprimer l\'horaire';

  @override
  String get screensaverNoTimes => 'Pas encore d\'horaires';

  @override
  String get screensaverTimeHelp =>
      'Un économiseur d\'écran à partir de cette heure.';

  @override
  String get screensaverPickTime => 'Choisissez une heure.';

  @override
  String get screensaverDefault => 'Par défaut';

  @override
  String get screensaverOn => 'Activé';

  @override
  String get screensaverOff => 'Désactivé';

  @override
  String get screensaverBrightness => 'Luminosité';

  @override
  String get screensaverBrightnessFollow =>
      'Suit le paramètre de luminosité de l\'économiseur d\'écran.';

  @override
  String get screensaverBrightnessExceptBlack =>
      'S\'applique à tous les modes sauf Noir.';

  @override
  String get screensaverScreenOffFollow =>
      'Suit le paramètre « Éteindre l\'écran après ».';

  @override
  String get screensaverScreenOnHours =>
      'Garde l\'écran allumé pendant ces heures.';

  @override
  String get screensaverScreenOffHelp =>
      'Coupe l\'alimentation de l\'affichage une fois l\'économiseur d\'écran actif depuis cette durée. Nécessite l\'autorisation Administrateur de l\'appareil.';

  @override
  String get screensaverScreenOffNever => 'Écran jamais éteint';

  @override
  String get screensaverMotion => 'Fermer sur mouvement';

  @override
  String get screensaverFace => 'Fermer sur visage';

  @override
  String get screensaverProximity => 'Fermer sur proximité';

  @override
  String get screensaverPerson => 'Fermer sur présence';

  @override
  String get screensaverWidgets => 'Widgets';

  @override
  String get screensaverGlance => 'En un coup d\'œil';

  @override
  String get screensaverNowPlaying =>
      'Afficher Lecture en cours à côté de l\'économiseur d\'écran';

  @override
  String get screensaverNowPlayingHelp =>
      '« Par défaut » suit la disposition globale. « Activé » utilise une disposition partagée quand Lecture en cours est activée. « Désactivé » masque Lecture en cours pendant ces heures.';

  @override
  String get screensaverCameraRequired =>
      'Nécessite la caméra. Activez-la d\'abord dans les paramètres de la Caméra.';

  @override
  String get screensaverNotAvailable => 'Non disponible sur cet appareil.';

  @override
  String get screensaverSummaryMotionOn => 'Mouvement activé';

  @override
  String get screensaverSummaryMotionOff => 'Mouvement désactivé';

  @override
  String get screensaverSummaryFaceOn => 'Visage activé';

  @override
  String get screensaverSummaryFaceOff => 'Visage désactivé';

  @override
  String get screensaverSummaryProximityOn => 'Proximité activée';

  @override
  String get screensaverSummaryProximityOff => 'Proximité désactivée';

  @override
  String get screensaverSummaryPersonOn => 'Présence activée';

  @override
  String get screensaverSummaryPersonOff => 'Présence désactivée';

  @override
  String get screensaverSummaryWidgetsOn => 'Widgets activés';

  @override
  String get screensaverSummaryWidgetsOff => 'Widgets désactivés';

  @override
  String get screensaverSummaryGlanceOn => 'En un coup d\'œil activé';

  @override
  String get screensaverSummaryGlanceOff => 'En un coup d\'œil désactivé';

  @override
  String get screensaverSummaryNowPlayingOn => 'Lecture en cours activée';

  @override
  String get screensaverSummaryNowPlayingOff => 'Lecture en cours désactivée';

  @override
  String screensaverBrightnessPercent(String percent) {
    return 'Luminosité $percent %';
  }

  @override
  String screensaverScreenOffAfter(String minutes) {
    return 'Écran éteint après $minutes min';
  }

  @override
  String get screensaverWeatherMood => 'Ambiance météo';

  @override
  String get screensaverWeatherMoodPage => 'Économiseur d’écran Ambiance météo';

  @override
  String get screensaverWeatherMoodSummary => 'Entité météo, éclairs, aperçu';

  @override
  String get settingScreensaverWeatherEntityTitle => 'Entité météo';

  @override
  String get settingScreensaverWeatherEntityDescription =>
      'L’entité météo Home Assistant qui contrôle la scène animée. Le jour, l’aube/crépuscule et la nuit suivent sun.sun, avec l’heure locale comme solution de repli.';

  @override
  String get settingScreensaverWeatherLightningTitle => 'Éclairs';

  @override
  String get settingScreensaverWeatherLightningDescription =>
      'Afficher les éclairs et l’illumination des nuages pendant les orages.';

  @override
  String get screensaverWeatherMoodSelectEntity =>
      'Sélectionnez une entité météo dans Paramètres > Économiseur d’écran > Ambiance météo.';

  @override
  String get screensaverWeatherPreviewGroup => 'Aperçu météo';

  @override
  String get settingScreensaverWeatherPreviewTitle => 'Activer l’aperçu météo';

  @override
  String get settingScreensaverWeatherPreviewDescription =>
      'Affiche la scène sélectionnée à la place de la météo actuelle. Désactivez l’aperçu pour suivre à nouveau Home Assistant.';

  @override
  String get settingScreensaverWeatherPreviewConditionTitle => 'Type de météo';

  @override
  String get settingScreensaverWeatherPreviewConditionDescription =>
      'La scène météo animée à afficher dans l’aperçu.';

  @override
  String get settingScreensaverWeatherPreviewPeriodTitle =>
      'Moment de la journée';

  @override
  String get settingScreensaverWeatherPreviewPeriodDescription =>
      'Choisir la version de jour, d’aube/crépuscule ou de nuit de la scène.';

  @override
  String get screensaverWeatherPreviewSunny => 'Ciel dégagé';

  @override
  String get screensaverWeatherPreviewPartlycloudy => 'Partiellement nuageux';

  @override
  String get screensaverWeatherPreviewCloudy => 'Nuageux';

  @override
  String get screensaverWeatherPreviewRainy => 'Pluie';

  @override
  String get screensaverWeatherPreviewPouring => 'Forte pluie';

  @override
  String get screensaverWeatherPreviewSnowy => 'Neige';

  @override
  String get screensaverWeatherPreviewSnowyRainy => 'Neige et pluie';

  @override
  String get screensaverWeatherPreviewFog => 'Brouillard';

  @override
  String get screensaverWeatherPreviewHail => 'Grêle';

  @override
  String get screensaverWeatherPreviewLightning => 'Éclairs';

  @override
  String get screensaverWeatherPreviewLightningRainy => 'Éclairs et pluie';

  @override
  String get screensaverWeatherPreviewWindy => 'Vent';

  @override
  String get screensaverWeatherPreviewWindyVariant => 'Vent et nuages';

  @override
  String get screensaverWeatherPreviewExceptional => 'Météo exceptionnelle';

  @override
  String get screensaverWeatherPreviewDay => 'Jour';

  @override
  String get screensaverWeatherPreviewNight => 'Nuit';

  @override
  String get settingScreensaverWeatherClockTitle => 'Activer l’horloge';

  @override
  String get settingScreensaverWeatherClockDescription =>
      'Afficher une horloge numérique sur la scène météo.';

  @override
  String get screensaverWeatherTextShadowDescription =>
      'Ajouter une ombre au texte pour le rendre plus lisible sur la scène météo.';

  @override
  String get screensaverWeatherBarGroup => 'Informations météo';

  @override
  String get settingScreensaverWeatherBarTitle => 'Activer la barre météo';

  @override
  String get settingScreensaverWeatherBarDescription =>
      'Afficher les informations météo en direct en bas de l’écran.';

  @override
  String get settingScreensaverWeatherBarScaleTitle => 'Taille du texte';

  @override
  String get settingScreensaverWeatherBarScaleDescription =>
      'Ajuster la taille des informations météo de 50 à 200 pour cent.';

  @override
  String get settingScreensaverWeatherBarColorTitle => 'Couleur du texte';

  @override
  String get settingScreensaverWeatherBarColorDescription =>
      'La couleur des informations météo.';

  @override
  String get settingScreensaverWeatherBarOpacityTitle =>
      'Opacité de l’arrière-plan';

  @override
  String get settingScreensaverWeatherBarOpacityDescription =>
      'Assombrir la barre inférieure pour que les informations météo restent lisibles.';

  @override
  String get settingScreensaverWeatherBarTitlesTitle => 'Afficher les titres';

  @override
  String get settingScreensaverWeatherBarTitlesDescription =>
      'Nommer chaque mesure au-dessus de sa valeur. Sans titres, les valeurs ont la taille de la température.';

  @override
  String get screensaverWeatherBarHighLowDescription =>
      'Afficher les températures max. et min. du jour lorsque l’entité météo fournit une prévision quotidienne.';

  @override
  String get screensaverWeatherBarHumidityDescription =>
      'Afficher l’humidité lorsque l’entité météo la fournit.';

  @override
  String get screensaverWeatherBarWindDescription =>
      'Afficher la vitesse du vent lorsque l’entité météo la fournit.';

  @override
  String get screensaverWeatherBarVisibilityDescription =>
      'Afficher la visibilité lorsque l’entité météo la fournit.';

  @override
  String get settingScreensaverWeatherBlurTitle => 'Flou de la scène';

  @override
  String get settingScreensaverWeatherBlurDescription =>
      'Adoucir la scène météo animée tout en gardant l’horloge, la barre météo et les widgets nets.';

  @override
  String get screensaverWeatherPreviewTwilight => 'Aube/Crépuscule';

  @override
  String get screensaverWeatherBarFeelsLikeDescription =>
      'Affiche la température ressentie à la place de la température réelle lorsqu’elle est disponible.';

  @override
  String get settingScreensaverWebsiteUrlTitle => 'URL du site web';

  @override
  String get settingScreensaverWebsiteUrlDescription =>
      'Une page à afficher en plein écran. Elle doit autoriser l\'intégration (embedding).';

  @override
  String get settingScreensaverWebsiteZoomTitle => 'Niveau de zoom';

  @override
  String get settingScreensaverWebsiteZoomDescription =>
      'Met à l\'échelle l\'ensemble de la vue web de l\'économiseur d\'écran externe.';

  @override
  String get settingScreensaverWebsiteDoubleTapTitle =>
      'Double appui pour fermer';

  @override
  String get settingScreensaverWebsiteDoubleTapDescription =>
      'Les appuis simples interagissent avec le site web au lieu de fermer l\'économiseur d\'écran.';

  @override
  String get screensaverWebsiteSection => 'Économiseur d\'écran site web';

  @override
  String get screensaverOverlaySmallClock => 'Petite horloge';

  @override
  String get screensaverOverlayWeather => 'Météo';

  @override
  String get screensaverOverlayBattery => 'Batterie';

  @override
  String get screensaverOverlayClockNote =>
      'Masqué dans les modes d\'économiseur d\'écran Horloge numérique et Flux de caméras.';

  @override
  String get screensaverOverlayCameraNote =>
      'Masqué dans le mode d\'économiseur d\'écran Flux de caméras.';

  @override
  String get screensaverOverlayScale => 'Échelle';

  @override
  String get screensaverOverlayScaleHelp =>
      'Ajuste la taille de ce widget à votre écran.';

  @override
  String get screensaverOverlayFont => 'Famille de police';

  @override
  String get screensaverOverlayCorner => 'Coin';

  @override
  String get screensaverOverlayWidget => 'Widget';

  @override
  String get screensaverOverlayClock24 => 'Horloge 24 heures';

  @override
  String get screensaverOverlayClock24Help =>
      'Afficher une heure au format 24 heures plutôt qu\'AM/PM.';

  @override
  String get screensaverOverlayShowDate => 'Afficher la date';

  @override
  String get screensaverOverlayShowDateHelp =>
      'Ajouter une date courte sous l\'horloge.';

  @override
  String get screensaverOverlayPercentage => 'Afficher le pourcentage';

  @override
  String get screensaverOverlayPercentageHelp =>
      'Le niveau de charge à côté de l\'icône.';

  @override
  String get screensaverOverlayLow => 'Uniquement si la batterie est faible';

  @override
  String get screensaverOverlayLowHelp =>
      'Rester masqué tant que la charge n\'est pas descendue à 20 %.';

  @override
  String get screensaverOverlayShowName => 'Afficher le nom';

  @override
  String get screensaverOverlayShowNameHelp => 'Le nom sous la valeur.';

  @override
  String get screensaverOverlayShowIcon => 'Afficher l\'icône';

  @override
  String get screensaverOverlayShowIconHelp => 'L\'icône à côté de la valeur.';

  @override
  String get screensaverOverlayVisibleStates => 'États visibles';

  @override
  String get screensaverOverlayVisibleStatesHelp =>
      'Afficher le widget uniquement lorsque sa valeur fait partie de celles-ci, séparées par des virgules. Laisser vide pour toujours l\'afficher.';

  @override
  String get screensaverOverlayFontSystem => 'Système';

  @override
  String get screensaverOverlayFontSerif => 'Serif';

  @override
  String get screensaverOverlayFontCondensed => 'Condensée';

  @override
  String get screensaverOverlayFontMonospace => 'Monospace';

  @override
  String get screensaverOverlayFontCasual => 'Manuscrite décontractée';

  @override
  String get screensaverOverlayFontCursive => 'Cursive';

  @override
  String get screensaverOverlayColor => 'Couleur';

  @override
  String get screensaverOverlayWeatherEntity => 'Entité météo';

  @override
  String get screensaverOverlayWeatherRequired =>
      'Choisissez une entité météo.';

  @override
  String get screensaverOverlayLocationName => 'Nom du lieu';

  @override
  String get screensaverOverlayLocationHelp =>
      'Laissez vide pour masquer la ligne du lieu.';

  @override
  String get screensaverOverlayLocation => 'Lieu';

  @override
  String get screensaverOverlayLocationDetail =>
      'Le nom du lieu au-dessus de la température.';

  @override
  String get screensaverOverlayFeelsLike => 'Ressenti';

  @override
  String get screensaverOverlayFeelsLikeHelp =>
      'Affiche la température ressentie sur une ligne avec un libellé sous la température réelle.';

  @override
  String get screensaverOverlayFeelsLikeOnly => 'Ressenti uniquement';

  @override
  String get screensaverOverlayFeelsLikeOnlyHelp =>
      'Affiche la température ressentie avec le libellé « Ressenti » à la place de la température réelle.';

  @override
  String get screensaverOverlayForecast => 'Prévisions';

  @override
  String get screensaverOverlayForecastHelp =>
      'Les conditions météo, avec l\'icône correspondante.';

  @override
  String get screensaverOverlayHighLow => 'Max. et min.';

  @override
  String get screensaverOverlayHighLowHelp =>
      'Les températures maximale et minimale du jour.';

  @override
  String get screensaverOverlayForecastWidget => 'Prévisions météo';

  @override
  String get screensaverOverlayForecastDays => 'Jours affichés';

  @override
  String get screensaverOverlayForecastToday => 'Inclure aujourd\'hui';

  @override
  String get screensaverOverlayForecastTodayHelp =>
      'Commence la liste par les prévisions du jour.';

  @override
  String get screensaverOverlayForecastColored => 'Icônes en couleur';

  @override
  String get screensaverOverlayForecastColoredHelp =>
      'Affiche les icônes météo dans leurs propres couleurs.';

  @override
  String get screensaverOverlayHumidity => 'Humidité';

  @override
  String get screensaverOverlayWind => 'Vitesse du vent';

  @override
  String get screensaverOverlayVisibility => 'Visibilité';

  @override
  String screensaverWeatherFeelsLikeValue(String temperature) {
    return 'Ressenti : $temperature';
  }

  @override
  String get settingScreensaverWidgetsEnabledTitle =>
      'Activer les widgets de l\'économiseur d\'écran';

  @override
  String get settingScreensaverWidgetsEnabledDescription =>
      'Petites superpositions dans les coins de l\'économiseur d\'écran.';

  @override
  String get settingScreensaverWidgetsTitle => 'Widgets';

  @override
  String get settingScreensaverWidgetsDescription =>
      'Petites superpositions dans les coins de l\'économiseur d\'écran.';

  @override
  String get settingScreensaverWidgetScaleTitle =>
      'Mise à l\'échelle globale des widgets';

  @override
  String get settingScreensaverWidgetScaleDescription =>
      'Ajuste la taille de tous les widgets à votre écran. Chaque widget conserve sa propre échelle par rapport aux autres.';

  @override
  String get settingScreensaverWidgetFontTitle => 'Famille de police globale';

  @override
  String get settingScreensaverWidgetFontDescription =>
      'La police avec laquelle chaque widget est dessiné. Un widget peut choisir la sienne.';

  @override
  String get settingScreensaverWidgetFontWeightTitle =>
      'Graisse de police globale';

  @override
  String get settingScreensaverWidgetFontWeightDescription =>
      'Épaisseur du texte de chaque widget. Par défaut, chaque ligne garde sa propre graisse. Un widget peut choisir la sienne.';

  @override
  String get settingScreensaverWidgetTextShadowTitle => 'Ombre portée du texte';

  @override
  String get settingScreensaverWidgetTextShadowDescription =>
      'Ajouter une ombre portée au texte des widgets pour la lisibilité sur les photos.';

  @override
  String get settingScreensaverVignetteStrengthTitle =>
      'Intensité du vignettage';

  @override
  String get settingScreensaverVignetteStrengthDescription =>
      'Opacité de l\'ombrage sombre derrière les widgets, pour la lisibilité sur les photos claires. 0 le désactive.';

  @override
  String get screensaverOverlayWidgetsEmpty => 'Pas encore de widgets';

  @override
  String get screensaverOverlayShow => 'Afficher ce widget';

  @override
  String get screensaverOverlayRemove => 'Supprimer le widget';

  @override
  String get screensaverOverlayAdd => 'Ajouter un widget';

  @override
  String get screensaverOverlayAddHelp =>
      'Une petite horloge, la météo, la batterie ou une entité dans un coin.';

  @override
  String get screensaverOverlayWidgetsHint =>
      'Superpositions en coin et leur échelle';

  @override
  String get settingsSearchHint => 'Rechercher dans les paramètres';

  @override
  String get settingsSearchClear => 'Effacer la recherche';

  @override
  String get settingsSearchResults => 'Résultats de recherche';

  @override
  String settingsSearchEmpty(String query) {
    return 'Aucun paramètre ne correspond à « $query ».';
  }

  @override
  String get searchInstallApk =>
      'Envoyez un APK de Kiosk Satellite via l\'administration à distance et installez-le.';

  @override
  String get searchPermissionsHelp =>
      'Chaque autorisation Android utilisable par l\'application, avec son statut : microphone, caméra, notifications, batterie sans restriction, affichage par-dessus d\'autres applications, modification des paramètres système, protection de l\'interface système, administrateur de l\'appareil, accès à tous les fichiers, accès à l\'utilisation et localisation.';

  @override
  String get searchServiceStatus => 'État du service';

  @override
  String get searchServiceHelp =>
      'Indique si le Kiosk Satellite Service est en cours d\'exécution et ce qu\'il maintient actif.';

  @override
  String get searchServicePermissions =>
      'Les autorisations dont le Kiosk Satellite Service a besoin.';

  @override
  String get searchIntercomKiosks =>
      'Les kiosques connus et si chacun peut recevoir un appel.';

  @override
  String get searchHaValidate =>
      'Vérifiez l\'URL et le jeton auprès de votre Home Assistant.';

  @override
  String get searchHaProxy =>
      'Servir un Home Assistant en http simple via un proxy sécurisé intégré à l\'application.';

  @override
  String get searchHaDashboard =>
      'Choisissez le tableau de bord et la vue que le kiosque affiche.';

  @override
  String get searchKioskPermissions =>
      'Les autorisations dont les protections du kiosque et du verrouillage ont besoin.';

  @override
  String get searchHomeStatus => 'État de l\'écran d\'accueil';

  @override
  String get searchHomeHelp =>
      'Indique si Kiosk Satellite est l\'écran d\'accueil de l\'appareil, et où finaliser sa définition comme écran par défaut.';

  @override
  String get searchMasterVolume =>
      'Le volume de l\'appareil, dont dépendent les curseurs multimédia et assistant.';

  @override
  String get searchSmallClock =>
      'Un widget horloge dans un coin de l\'économiseur d\'écran.';

  @override
  String get searchBattery =>
      'Un widget batterie dans un coin de l\'économiseur d\'écran : la charge de cet appareil.';

  @override
  String get searchWeatherForecast =>
      'Un widget de prévisions dans un coin de l\'économiseur d\'écran : les prochains jours, avec leurs maximales et minimales.';

  @override
  String get searchPersonPermission =>
      'L\'autorisation d\'accès aux journaux dont le capteur de présence de l\'appareil a besoin.';

  @override
  String get searchSonosSpeakers =>
      'Les enceintes Sonos connues de cet appareil, une recherche sur le réseau et un champ d\'adresse.';

  @override
  String get voiceAppearanceHint =>
      'Habillage de la superposition, thème, barre d\'activité, taille du texte';

  @override
  String get voiceSkin => 'Habillage';

  @override
  String get voiceSkinHelp =>
      'L\'apparence de la superposition de l\'assistant vocal.';

  @override
  String get voiceSkin1 => 'Habillage de l\'Assistant 1';

  @override
  String get voiceSkin1Help =>
      'L\'apparence de la superposition quand l\'Assistant 1 répond.';

  @override
  String get voiceSkin2 => 'Habillage de l\'Assistant 2';

  @override
  String get voiceSkin2Help =>
      'L\'apparence de la superposition quand l\'Assistant 2 répond.';

  @override
  String get voiceTheme => 'Mode du thème';

  @override
  String get voiceThemeHelp => 'Rendu clair ou sombre de la superposition.';

  @override
  String get voiceReactive => 'Barre d\'activité réactive';

  @override
  String get voiceReactiveHelp =>
      'La barre d\'activité réagit à l\'audio. NON RECOMMANDÉ pour les appareils peu puissants comme l\'Echo Show.';

  @override
  String get voiceRate => 'Fréquence de mise à jour de la barre réactive';

  @override
  String get voiceRateHelp =>
      'Fréquence de rafraîchissement de la barre d\'activité. Une valeur plus élevée est plus fluide mais utilise davantage le CPU.';

  @override
  String get voiceScaleHelp => 'La taille du texte de la superposition.';

  @override
  String get voiceUpdateIntegration =>
      'Mettez à jour l\'intégration Voice Satellite dans Home Assistant pour contrôler ces paramètres depuis le kiosque.';

  @override
  String get voiceDashboardRequired =>
      'Disponible tant que le kiosque affiche votre tableau de bord Home Assistant.';

  @override
  String get voiceSkinUnavailablePlugin => 'Habillage de plugin indisponible';

  @override
  String get voiceSkinDefault => 'Selon l\'habillage';

  @override
  String get voiceBackground => 'Arrière-plan';

  @override
  String get voiceBackgroundHelp =>
      'La part du tableau de bord visible à travers.';

  @override
  String get voicePreview => 'Aperçu';

  @override
  String get voicePreviewHelp =>
      'Affiche la superposition sur cet écran pendant cinq secondes.';

  @override
  String get voicePreviewRemoteHelp =>
      'Affiche la superposition sur l\'écran du kiosque pendant cinq secondes.';

  @override
  String get settingVoiceThemeTitle => 'Thème';

  @override
  String get settingVoiceThemeDescription =>
      'Auto suit le thème de Home Assistant.';

  @override
  String get settingVoiceBackgroundDescription =>
      'La part du tableau de bord visible à travers. Selon l\'habillage à -1.';

  @override
  String get settingVoiceTextScaleTitle => 'Taille du texte';

  @override
  String get settingVoiceReactiveBarTitle => 'Barre d\'activité réactive';

  @override
  String get settingVoiceReactiveBarDescription =>
      'La barre suit votre voix et la réponse.';

  @override
  String get voicePreviewCommand => 'Quel temps fait-il ?';

  @override
  String get voicePreviewAnswer =>
      'Ensoleillé et 22° en ce moment, avec une légère brise.';

  @override
  String get settingVoiceOverlayModeTitle => 'Mode de l\'overlay';

  @override
  String get settingVoiceOverlayModeDescription =>
      'Ancré affiche une petite bulle au-dessus du tableau de bord. Les résultats enrichis comme les images, la météo ou les vidéos ne s\'affichent pas.';

  @override
  String get voiceOverlayFullScreen => 'Plein écran';

  @override
  String get voiceOverlayDocked => 'Ancré';

  @override
  String get voiceListeningEllipsis => 'À l\'écoute…';

  @override
  String get voiceSkinVoiceOnly => 'Voix seule';

  @override
  String get voiceAssistant1 => 'Assistant 1';

  @override
  String get voiceAssistant1Help => 'Répond au mot de réveil 1.';

  @override
  String get voiceAssistant2 => 'Assistant 2';

  @override
  String get voiceAssistant2Help => 'Répond au mot de réveil 2.';

  @override
  String get voicePipelines => 'Pipelines';

  @override
  String get voicePreferred => 'Préféré';

  @override
  String get voiceNone => 'Aucun';

  @override
  String get voiceThisKiosk => 'Ce kiosque';

  @override
  String get voiceSelectFailed =>
      'Impossible de le modifier dans Home Assistant.';

  @override
  String get settingVoiceSeamlessWakeTitle =>
      'Parler juste après le mot de réveil';

  @override
  String get settingVoiceSeamlessWakeAssistDescription =>
      'Ignore le son de réveil et garde ce que vous dites juste après le mot de réveil. Uniquement pour les pipelines Assist, pas pour les conversations en temps réel.';

  @override
  String get settingVoiceFollowupDelayTitle => 'Délai avant le suivi';

  @override
  String get settingVoiceFollowupDelayDescription =>
      'Une pause avant d\'écouter la réponse à une question.';

  @override
  String get settingVoiceFollowupChimeTitle => 'Son avant un suivi';

  @override
  String get settingVoiceFollowupChimeDescription =>
      'Joue le son de réveil quand l\'écoute reprend.';

  @override
  String get settingVoiceTtsOutputTitle => 'Jouer les sons sur';

  @override
  String get settingVoiceTtsOutputDescription =>
      'Les sons, réponses, annonces et alertes de minuteur sont joués sur cette enceinte.';

  @override
  String get settingVoiceTtsOutputModeTitle => 'Jouer comme';

  @override
  String get settingVoiceTtsOutputModeDescription =>
      'Une annonce permet à l\'enceinte de mettre sa musique en pause et de la reprendre. La lecture normale relance la musique ensuite, pour les enceintes qui ignorent les annonces.';

  @override
  String get settingVoiceTtsOutputVolumeTitle => 'Volume des annonces';

  @override
  String get settingVoiceTtsOutputVolumeDescription =>
      'Les enceintes Sonos et Music Assistant jouent les sons à ce volume, puis reviennent au leur. Réglez sur 0 pour garder le volume de l\'enceinte.';

  @override
  String get voiceOptionAnnouncement => 'Annonce';

  @override
  String get voiceOptionNormalPlayback => 'Lecture normale';

  @override
  String get voiceChimesPage => 'Carillons';

  @override
  String get voiceChimesPreview => 'Écouter sur le kiosque';

  @override
  String get voiceChimesPreviewFailed => 'Impossible de lire le son.';

  @override
  String get voiceChimesHelp =>
      'Choisissez les sons de ce kiosque. Envoyez ici vos fichiers personnalisés. Les sons enregistrés dans Home Assistant ne sont pas utilisés pour les carillons locaux.';

  @override
  String get voiceChimeWakeTitle => 'Son de réveil';

  @override
  String get voiceChimeWakeDescription =>
      'Joué quand Voice Satellite commence à écouter.';

  @override
  String get voiceChimeDoneTitle => 'Son de fin';

  @override
  String get voiceChimeDoneDescription =>
      'Joué quand une interaction vocale se termine.';

  @override
  String get voiceChimeErrorTitle => 'Son d\'erreur';

  @override
  String get voiceChimeErrorDescription =>
      'Joué quand une interaction vocale échoue.';

  @override
  String get voiceChimeTimerTitle => 'Son du minuteur';

  @override
  String get voiceChimeTimerDescription =>
      'Répété à la fin d\'un minuteur jusqu\'à ce que vous le fermiez.';

  @override
  String get voiceChimeAnnounceTitle => 'Son d\'annonce';

  @override
  String get voiceChimeAnnounceDescription =>
      'Joué avant une annonce de Voice Satellite, sauf si l\'annonce fournit son propre son.';

  @override
  String get settingVoiceWakeSoundTitle => 'Jouer les sons';

  @override
  String get settingVoiceWakeSoundDescription =>
      'Les sons de réveil, de fin et d\'erreur.';

  @override
  String get voiceChimeWakeVolumeTitle => 'Volume du son de réveil';

  @override
  String get voiceChimeDoneVolumeTitle => 'Volume du son de fin';

  @override
  String get voiceChimeErrorVolumeTitle => 'Volume du son d\'erreur';

  @override
  String get voiceChimeTimerVolumeTitle => 'Volume du son du minuteur';

  @override
  String get voiceChimeAnnounceVolumeTitle => 'Volume du son d\'annonce';

  @override
  String get voiceChimeVolumeDescription =>
      'Une proportion du volume de l\'assistant.';

  @override
  String get voiceChimesSoundsHint =>
      'Sons de réveil, de fin, d\'erreur et d\'annonce';

  @override
  String get voiceCompanionScreens => 'Écrans compagnons';

  @override
  String get voiceCompanionScreensHint =>
      'Afficher les sessions vocales sur d\'autres kiosques ou celles d\'un autre kiosque ici';

  @override
  String get voiceCompanionPairedScreens => 'Écrans compagnons associés';

  @override
  String get voiceCompanionRemoved => 'Retiré';

  @override
  String get voiceCompanionNotConnected => 'Non connecté';

  @override
  String get voiceCompanionInvitation => 'Invitation';

  @override
  String get voiceCompanionInvitationRow =>
      'Invitation à afficher ses sessions vocales sur cet écran.';

  @override
  String get voiceCompanionDecline => 'Refuser';

  @override
  String get voiceCompanionAccept => 'Accepter';

  @override
  String get voiceCompanionShows => 'Kiosque associé';

  @override
  String get voiceCompanionRefused =>
      'Ce kiosque n\'a plus cet écran dans sa liste.';

  @override
  String get voiceCompanionShowsHere =>
      'Ses sessions Voice Satellite s\'affichent sur cet écran.';

  @override
  String get voiceCompanionWaiting =>
      'En attente d\'une invitation. Sur le kiosque dont cet écran doit afficher les sessions vocales, ouvrez Voice Satellite, Écrans compagnons et ajoutez celui-ci.';

  @override
  String get voiceCompanionStopTitle => 'Ne plus afficher ce kiosque ?';

  @override
  String get voiceCompanionStopMessage =>
      'Ses sessions vocales ne s\'affichent plus ici. Il peut inviter à nouveau cet écran.';

  @override
  String get voiceCompanionRemove => 'Retirer';

  @override
  String get voiceCompanionAdd => 'Ajouter un écran compagnon';

  @override
  String get voiceCompanionAddHelp =>
      'Un écran compagnon affiche les sessions Voice Satellite de ce kiosque. Activez d\'abord le mode écran compagnon sur ce kiosque.';

  @override
  String get voiceCompanionPending => 'En attente de son accord';

  @override
  String get voiceCompanionDeclined => 'A refusé l\'invitation';

  @override
  String get voiceCompanionLeft => 'N\'affiche plus ce kiosque';

  @override
  String get voiceCompanionShowsThis =>
      'Affiche les sessions Voice Satellite de cet appareil.';

  @override
  String get voiceCompanionRemoveMessage =>
      'Les sessions vocales de ce kiosque ne s\'affichent plus sur cet écran.';

  @override
  String get voiceCompanionUnsupported =>
      'Nécessite une version plus récente de Kiosk Satellite';

  @override
  String get voiceCompanionModeOffThere =>
      'Le mode écran compagnon y est désactivé';

  @override
  String get voiceCompanionShowsAnother => 'Affiche un autre kiosque';

  @override
  String get voiceCompanionNoKiosks =>
      'Aucun autre kiosque trouvé sur ce réseau.';

  @override
  String get voiceCompanionInviteTitle => 'Invitation d\'écran compagnon';

  @override
  String get voiceCompanionInviteMessage =>
      'Ses sessions vocales s\'affichent désormais sur cet écran. Vous pouvez arrêter à tout moment dans Paramètres, Voice Satellite, Écrans compagnons.';

  @override
  String get voiceCompanionStatusWaiting =>
      'Écran compagnon. En attente d\'une invitation.';

  @override
  String get voiceCompanionNotPaired => 'Non associé';

  @override
  String get voiceCompanionScreen => 'Écran compagnon';

  @override
  String get voiceCompanionErrorVoiceOff =>
      'Voice Satellite est désactivé sur ce kiosque';

  @override
  String get voiceCompanionErrorOffline => 'Ce kiosque n\'est pas en ligne';

  @override
  String get voiceCompanionErrorListed => 'Ce kiosque est déjà dans la liste';

  @override
  String get voiceCompanionErrorNoAnswer => 'Ce kiosque n\'a pas répondu';

  @override
  String get voiceCompanionErrorRefused => 'Ce kiosque a refusé l\'invitation';

  @override
  String get voiceCompanionErrorNoScreen => 'Cet écran compagnon n\'existe pas';

  @override
  String get voiceCompanionErrorNoInvite => 'Aucune invitation en attente';

  @override
  String get voiceCompanionErrorNotCompanion =>
      'Ce n\'est pas un écran compagnon';

  @override
  String get settingVoiceCompanionModeTitle =>
      'Activer le mode écran compagnon';

  @override
  String get settingVoiceCompanionModeDescription =>
      'Affiche sur cet écran les sessions Voice Satellite d\'un autre kiosque au lieu d\'exécuter Voice Satellite ici.';

  @override
  String voiceCompanionShowsSessionsOf(String name) {
    return 'Affiche les sessions vocales de $name.';
  }

  @override
  String get settingVoiceShowCommandTitle => 'Afficher ce que vous avez dit';

  @override
  String get settingVoiceShowCommandDescription =>
      'Votre commande au-dessus de la réponse.';

  @override
  String get settingVoiceShowAnswerTitle => 'Afficher la réponse';

  @override
  String get settingVoiceShowAnswerDescription =>
      'La réponse au fur et à mesure qu\'elle est prononcée.';

  @override
  String get settingVoiceShowToolsTitle => 'Afficher l\'utilisation des outils';

  @override
  String get settingVoiceShowToolsDescription =>
      'Une ligne pour chaque action de l\'assistant.';

  @override
  String get settingVoiceHideSentimentTagsTitle =>
      'Masquer les balises d\'émotion';

  @override
  String get settingVoiceHideSentimentTagsDescription =>
      'Omet les balises comme [happy] que certains assistants ajoutent.';

  @override
  String get settingVoiceAnswerLingerTitle => 'Garder la réponse à l\'écran';

  @override
  String get settingVoiceAnswerLingerDescription =>
      'Après que la réponse a été prononcée.';

  @override
  String get settingVoiceResultsLingerTitle =>
      'Garder les résultats à l\'écran';

  @override
  String get settingVoiceResultsLingerDescription =>
      'Images, météo et autres résultats. 0 les garde jusqu\'à ce que vous les fermiez.';

  @override
  String get settingVoiceAnnouncementLingerTitle => 'Durée des annonces';

  @override
  String get settingVoiceAnnouncementLingerDescription =>
      'Après qu\'une annonce a été prononcée.';

  @override
  String get voiceEngine => 'Moteur';

  @override
  String get voiceEngineHelp =>
      'Démarrer ou arrêter le moteur Voice Satellite.';

  @override
  String get voiceAssigned => 'Satellite assigné';

  @override
  String get voiceAssignedHelp =>
      'L\'entité assist_satellite sous laquelle ce kiosque s\'identifie dans Home Assistant. La modifier recharge le tableau de bord.';

  @override
  String get voiceAssignedSearch =>
      'L\'entité assist_satellite sous laquelle ce kiosque s\'identifie dans Home Assistant.';

  @override
  String get voiceNoneAssigned => 'Aucun assigné';

  @override
  String get voiceAutoStart => 'Démarrage automatique';

  @override
  String get voiceAutoStartHelp =>
      'Démarrer automatiquement Voice Satellite au chargement du tableau de bord.';

  @override
  String get voiceMuteHelp => 'Arrêter d\'écouter les mots de réveil.';

  @override
  String get voicePipeline1 => 'Pipeline Assist 1';

  @override
  String get voicePipeline1Help =>
      'Le pipeline Assist par lequel passent les commandes vocales.';

  @override
  String get voicePipeline2 => 'Pipeline Assist 2';

  @override
  String get voicePipeline2Help =>
      'Le pipeline utilisé lorsque le second mot de réveil se déclenche.';

  @override
  String get voiceVad => 'Détection de fin de parole';

  @override
  String get voiceVadHelp =>
      'Durée de la pause qui met fin à une commande vocale.';

  @override
  String get voiceMutedWarning =>
      'Désactiver l\'avertissement de microphone coupé';

  @override
  String get voiceMutedWarningHelp =>
      'Masquer l\'avertissement de microphone coupé au démarrage et chaque fois que le microphone du satellite est coupé.';

  @override
  String get voiceDebug => 'Journalisation de débogage';

  @override
  String get voiceDebugHelp =>
      'Afficher les informations de débogage de Voice Satellite dans la console du navigateur.';

  @override
  String get voiceVersion => 'Version de Voice Satellite';

  @override
  String get voiceVersionHelp =>
      'La version de l\'intégration installée dans Home Assistant.';

  @override
  String get voiceVadDefault => 'Par défaut';

  @override
  String get voiceVadRelaxed => 'Tolérante';

  @override
  String get voiceVadAggressive => 'Agressive';

  @override
  String get voiceGeneral => 'Général';

  @override
  String get voiceStart => 'Démarrer';

  @override
  String get voiceNotavailable => 'Non disponible';

  @override
  String get voiceDisabled => 'Désactivé';

  @override
  String get settingWakeWordBackgroundTitle =>
      'Continuer à écouter en arrière-plan';

  @override
  String get settingWakeWordBackgroundDescription =>
      'Continuer à écouter le mot de réveil pendant qu\'une autre application est au premier plan, et revenir au premier plan dès qu\'il est détecté. Nécessite une notification permanente et l\'affichage par-dessus d\'autres applications.';

  @override
  String get settingWakeWordReturnToBackgroundTitle =>
      'Revenir à l\'application précédente';

  @override
  String get settingWakeWordReturnToBackgroundDescription =>
      'Revenir à l\'application précédente ou à l\'écran d\'accueil une fois qu\'une interaction vocale a ramené Kiosk Satellite au premier plan puis s\'est terminée.';

  @override
  String get voiceAssistant => 'Assistant';

  @override
  String get voiceConversation => 'Conversation';

  @override
  String get voiceTimers => 'Minuteurs';

  @override
  String get voiceAssistantHint => 'Pipelines, suivis';

  @override
  String get voiceConversationHint =>
      'Ce que la superposition affiche et pendant combien de temps';

  @override
  String get voiceSectionFollowUp => 'Suivi';

  @override
  String get voiceSectionLinger => 'Durée d\'affichage';

  @override
  String get voiceSectionOnScreen => 'À l\'écran';

  @override
  String get voiceSectionPills => 'Pastilles';

  @override
  String get voiceSectionSpeaker => 'Enceinte';

  @override
  String get voiceSectionRecognition => 'Recognition';

  @override
  String get voiceSectionTrimming => 'Trimming';

  @override
  String get voiceSectionWakeWordVerifier => 'Wake Word Verifier';

  @override
  String get voiceSectionWakeWordAligner => 'Wake Word Aligner';

  @override
  String get voiceSectionIsolation => 'Isolation';

  @override
  String get voiceSectionWakeCommand => 'Mot de réveil et commande';

  @override
  String get voiceSectionTimerEnds => 'Quand un minuteur se termine';

  @override
  String get voiceSectionSharedTimers => 'Minuteurs partagés';

  @override
  String get voiceStatusEsphomeOff => 'Le serveur ESPHome est désactivé.';

  @override
  String get voiceStatusNotAdded =>
      'Ce kiosque n\'est pas encore ajouté à Home Assistant.';

  @override
  String get voiceStatusMuted => 'Le microphone est coupé.';

  @override
  String get voiceStatusNotListening => 'Le mot de réveil n\'écoute pas.';

  @override
  String get voiceStatusListening => 'À l\'écoute du mot de réveil.';

  @override
  String get voiceWordNotAdded => 'Non ajouté';

  @override
  String get voiceWordMuted => 'Coupé';

  @override
  String get voiceWordBusy => 'Occupé';

  @override
  String get voiceWordListening => 'À l\'écoute';

  @override
  String get voiceWordNotListening => 'N\'écoute pas';

  @override
  String get voiceWordAdded => 'Ajouté';

  @override
  String get voiceHaAddAgainHint =>
      'Ajoutez ce kiosque dans Paramètres, Appareils et services de Home Assistant, où il apparaît comme découvert. Si Home Assistant le connaissait déjà, il y demande la nouvelle Clé de chiffrement de la page ESPHome.';

  @override
  String get voiceHaEsphomeOff =>
      'Activez le serveur ESPHome pour que Home Assistant puisse ajouter ce kiosque comme satellite.';

  @override
  String get voiceWordReloadNeeded => 'Rechargement requis';

  @override
  String get voiceHaSelectsReloadHint =>
      'Home Assistant n\'a pas chargé les sélecteurs Assistant et Mot de réveil. Rechargez l\'entrée ESPHome de ce kiosque dans Paramètres, Appareils et services. Redémarrer Home Assistant fonctionne aussi.';

  @override
  String get voiceTurnOn => 'Activer';

  @override
  String get voiceRollbackTitle => 'Revenir au tableau de bord';

  @override
  String get voiceRollbackDescription =>
      'Revenir à l\'intégration Voice Satellite. Rien de ce qui est réglé ici n\'est perdu.';

  @override
  String get voiceRollbackConfirm => 'Revenir au tableau de bord ?';

  @override
  String get voiceRollbackBody =>
      'Le tableau de bord exécute à nouveau Voice Satellite via l\'intégration, avec ses réglages précédents. Ce que vous réglez ici est conservé pour la prochaine fois.';

  @override
  String get voiceRollbackSwitch => 'Revenir';

  @override
  String get voiceMigrateNotice =>
      'Voice Satellite est actuellement installé comme intégration dans Home Assistant. Migrez vers une expérience native dans Kiosk Satellite.';

  @override
  String get voiceMigrate => 'Migrer';

  @override
  String get settingVoiceEnabledTitle => 'Activer Voice Satellite';

  @override
  String get settingVoiceEnabledDescription =>
      'Transforme ce kiosque en assistant vocal pour Home Assistant via son serveur ESPHome.';

  @override
  String get settingVoiceMuteTitle => 'Couper le microphone';

  @override
  String get settingVoiceMuteDescription =>
      'Arrêter d\'écouter le mot de réveil.';

  @override
  String get voiceMigrationTitle => 'Migrer Voice Satellite';

  @override
  String get voiceMigrationPick =>
      'Choisissez le satellite de l\'intégration Voice Satellite que ce kiosque remplace. Ses réglages sont repris sur ce kiosque.';

  @override
  String get voiceMigrationNoSatellites =>
      'L\'intégration Voice Satellite n\'a aucun satellite.';

  @override
  String get voiceMigrationIntro =>
      'Ce kiosque devient lui-même le satellite vocal. L\'intégration Voice Satellite n\'est plus nécessaire ensuite.';

  @override
  String get voiceMigrationCheckAgain => 'Vérifier à nouveau';

  @override
  String get voiceCheckHaBad =>
      'Non connecté. Vérifiez la configuration de Home Assistant.';

  @override
  String get voiceCheckEsphome => 'Ce kiosque dans Home Assistant';

  @override
  String get voiceCheckEsphomeOk => 'Ajouté via ESPHome.';

  @override
  String get voiceCheckEsphomeBad =>
      'Pas encore ajouté. Home Assistant affiche ce kiosque comme découvert dans Paramètres, Appareils et services. Ajoutez-le là-bas, puis revenez.';

  @override
  String get voiceCheckEsphomeOff =>
      'Le serveur ESPHome est désactivé. Activez-le, puis ajoutez ce kiosque dans Home Assistant.';

  @override
  String get voiceCheckAdmin => 'Jeton administrateur';

  @override
  String get voiceCheckAdminOk =>
      'L\'utilisation des outils et les résultats s\'afficheront.';

  @override
  String get voiceCheckAdminBad =>
      'Le jeton est celui d\'un utilisateur standard. Voice Satellite fonctionne, mais l\'utilisation des outils et les résultats ne s\'afficheront pas.';

  @override
  String get voiceCheckAdminUnknown =>
      'Impossible de vérifier le jeton. L\'utilisation des outils et les résultats nécessitent celui d\'un administrateur.';

  @override
  String get voiceCheckMicOk => 'Autorisé.';

  @override
  String get voiceCheckMicBad =>
      'Non autorisé. Accordez-le dans Autorisations système requises.';

  @override
  String get voiceTurnOnEsphome => 'Activer ESPHome';

  @override
  String get voiceMigrationPlan => 'Réglages à reprendre';

  @override
  String get voiceGroupVoice => 'Voix';

  @override
  String get voiceMigrationNotCarried =>
      'Non repris : le CSS personnalisé, le traitement du microphone du navigateur et la durée de mémoire de la conversation. Les modèles microWakeWord personnalisés fonctionnent depuis config/custom_wake_words dans Home Assistant.';

  @override
  String get voiceMigrationAutomations => 'Automatisations et scripts';

  @override
  String get voiceMigrationNoAutomations =>
      'Rien dans Home Assistant ne pointe vers l\'ancien satellite.';

  @override
  String get voiceKindAutomation => 'Automatisation';

  @override
  String get voiceKindScript => 'Script';

  @override
  String get voiceMigrationReady => 'Prêt à basculer';

  @override
  String get voiceMigrationReady1 =>
      'Ce kiosque écoute, répond et affiche la superposition.';

  @override
  String get voiceMigrationReadyOnboarding =>
      'Son Assistant et ses mots de réveil sont réglés dès que Home Assistant ajoute ce kiosque.';

  @override
  String get voiceMigrationReady2 =>
      'Le tableau de bord n\'exécute plus Voice Satellite sur ce kiosque.';

  @override
  String get voiceMigrationReady3 =>
      'L\'ancien satellite reste dans Home Assistant, inutilisé.';

  @override
  String get voiceMigrationSwitch => 'Basculer maintenant';

  @override
  String get voiceMigrationSwitching => 'Basculement…';

  @override
  String get voiceMigrationDone => 'Voice Satellite fonctionne maintenant ici';

  @override
  String get voiceCouldNotSwitch => 'Impossible de basculer';

  @override
  String get voiceMigrationDoneOnboarding =>
      'Terminez la configuration, puis ajoutez ce kiosque dans Home Assistant. Quand plus aucun appareil n\'utilise l\'intégration Voice Satellite, désinstallez-la depuis HACS.';

  @override
  String get voiceMigrationDoneHelp =>
      'Dites le mot de réveil pour l\'essayer. Quand plus aucun appareil n\'utilise l\'intégration Voice Satellite, désinstallez-la depuis HACS.';

  @override
  String get voiceMigrationRolledBack =>
      'Voice Satellite fonctionne à nouveau depuis le tableau de bord.';

  @override
  String get voiceDone => 'Terminé';

  @override
  String get voiceTryAgain => 'Réessayer';

  @override
  String get voiceStepSave => 'Enregistrer les réglages';

  @override
  String get voiceStepStop => 'Arrêter le moteur du tableau de bord';

  @override
  String get voiceStepStart => 'Commencer l\'écoute ici';

  @override
  String get voiceStepTurnOn => 'Activer Voice Satellite sur ce kiosque';

  @override
  String get voiceStepEntities =>
      'Régler les entités du kiosque dans Home Assistant';

  @override
  String get voiceStepCheck => 'Vérifier le satellite dans Home Assistant';

  @override
  String voiceMigrationStep(String n, String total) {
    return 'Étape $n sur $total';
  }

  @override
  String voiceMigrationStillPoint(String satellite) {
    return 'Ceux-ci pointent encore vers $satellite. Modifiez-les dans Home Assistant pour utiliser le satellite de ce kiosque. L\'assistant ne les modifie pas.';
  }

  @override
  String get voiceMigrationNotUp => 'Le satellite n\'a pas démarré à temps.';

  @override
  String get voiceMigrationNotReported =>
      'Home Assistant n\'a pas signalé le satellite.';

  @override
  String get voiceMigrationBusy => 'Une migration est déjà en cours.';

  @override
  String get voiceMicHeld =>
      'La détection du mot de réveil peut vous entendre.';

  @override
  String get voiceMicBlocked =>
      'Bloqué. Android ne redemandera pas l\'autorisation : autorisez le microphone dans les paramètres de l\'application.';

  @override
  String get voiceMicMissing => 'Sans cela, rien n\'écoute le mot de réveil.';

  @override
  String get voiceForegroundHeld =>
      'Kiosk Satellite peut revenir au premier plan quand il vous entend.';

  @override
  String get voiceForegroundMissing =>
      'Sans cela, le mot de réveil est entendu et rien ne se passe.';

  @override
  String get voiceNotificationHeld =>
      'La notification permanente qui active l\'écoute en arrière-plan.';

  @override
  String get voiceNotificationMissing =>
      'Nécessaire pour que l\'écoute en arrière-plan fonctionne de manière fiable.';

  @override
  String get voiceBatteryHeld =>
      'Android laissera l\'écouteur en fonctionnement.';

  @override
  String get voiceBatteryMissing =>
      'Sans cela, l\'écouteur est arrêté après quelques heures.';

  @override
  String get voicePermissionDirections =>
      'Accordez ceci directement sur l\'appareil : balayez depuis le bord gauche → Paramètres → Voice Satellite → Autorisations système requises.';

  @override
  String get voicePermissionsSearch =>
      'Le microphone et les autres autorisations dont la détection du mot de réveil a besoin.';

  @override
  String get voiceRealtime => 'Temps réel';

  @override
  String get voiceRealtimeProvidersHint =>
      'OpenAI, xAI Grok, Gemini, outils, parler pendant les réponses';

  @override
  String get voiceRealtimeToolsSection => 'Outils Home Assistant';

  @override
  String get voiceRealtimeProviderDefault => 'Par défaut du fournisseur';

  @override
  String get voiceRealtimeToolsCustom => 'Serveur MCP personnalisé';

  @override
  String get settingVoiceRealtimeEndpointTitle => 'Point de terminaison';

  @override
  String get settingVoiceRealtimeEndpointDescription =>
      'Laissez vide pour utiliser le fournisseur. Utilisez un relais sur votre réseau pour garder ce kiosque hors ligne.';

  @override
  String get settingVoiceRealtimeApiKeyTitle => 'Clé API';

  @override
  String get settingVoiceRealtimeApiKeyDescription =>
      'Laissez vide quand un relais l\'ajoute.';

  @override
  String get settingVoiceRealtimeModelTitle => 'Modèle';

  @override
  String get settingVoiceRealtimeVoiceTitle => 'Voix';

  @override
  String get settingVoiceRealtimeInstructionsTitle => 'Instructions';

  @override
  String get settingVoiceRealtimeInstructionsDescription =>
      'Le comportement de l\'assistant. Laissez vide pour un court texte par défaut.';

  @override
  String get settingVoiceRealtimeIdleSecondsTitle =>
      'Terminer après un silence';

  @override
  String get settingVoiceRealtimeIdleSecondsDescription =>
      'La conversation se termine après ce délai sans que personne ne parle.';

  @override
  String get settingVoiceRealtimeReasoningTitle => 'Effort de raisonnement';

  @override
  String get settingVoiceRealtimeReasoningDescription =>
      'Plus d\'effort répond mieux aux questions difficiles. Nécessite un modèle gpt-realtime-2.';

  @override
  String get settingVoiceRealtimeGeminiReasoningDescription =>
      'Plus d\'effort répond mieux aux questions difficiles. Nécessite un modèle qui réfléchit, comme gemini-3.8-live-extended-thinking.';

  @override
  String get settingVoiceRealtimeVercelReasoningDescription =>
      'Plus d\'effort répond mieux aux questions difficiles. Uniquement pour les modèles openai/gpt-realtime-2.';

  @override
  String get settingVoiceRealtimeGeminiSearchTitle => 'Recherche Google';

  @override
  String get settingVoiceRealtimeGeminiSearchBillingDescription =>
      'Permet au modèle de chercher des informations sur le web. Nécessite d\'activer la facturation pour la clé API.';

  @override
  String get settingVoiceRealtimeGeminiProactiveTitle =>
      'Ignorer ce qui ne lui est pas destiné';

  @override
  String get settingVoiceRealtimeGeminiProactiveDescription =>
      'Le modèle reste silencieux quand ce qu\'il entend ne lui est pas adressé. Expérimental chez Google.';

  @override
  String get settingVoiceRealtimeXaiWebSearchTitle => 'Recherche web';

  @override
  String get settingVoiceRealtimeXaiWebSearchDescription =>
      'Permet au modèle de chercher des informations sur le web.';

  @override
  String get settingVoiceRealtimeXaiXSearchTitle => 'Recherche X';

  @override
  String get settingVoiceRealtimeXaiXSearchDescription =>
      'Permet au modèle de chercher des publications sur X.';

  @override
  String get voiceRealtimeReasoningDefault => 'Par défaut du modèle';

  @override
  String get voiceRealtimeReasoningMinimal => 'Minimal';

  @override
  String get voiceRealtimeReasoningLow => 'Faible';

  @override
  String get voiceRealtimeReasoningMedium => 'Moyen';

  @override
  String get voiceRealtimeReasoningHigh => 'Élevé';

  @override
  String get voiceRealtimeReasoningExtraHigh => 'Très élevé';

  @override
  String get settingVoiceRealtimeSpeedTitle => 'Vitesse de parole';

  @override
  String get settingVoiceRealtimeSpeedDescription =>
      'La vitesse à laquelle l\'assistant parle.';

  @override
  String get settingVoiceRealtimeHistoryHoursTitle => 'Durée de la session';

  @override
  String get settingVoiceRealtimeHistoryHoursDescription =>
      'Ce qui a été dit pendant cette durée est repris dans la conversation suivante.';

  @override
  String get settingVoiceRealtimeTalkOverTitle => 'Parler pendant les réponses';

  @override
  String get settingVoiceRealtimeTalkOverDescription =>
      'Interrompez une réponse en parlant. Désactivez si l\'assistant s\'interrompt tout seul.';

  @override
  String get settingVoiceRealtimeTalkOverSensitivityTitle =>
      'Sensibilité d\'interruption';

  @override
  String get settingVoiceRealtimeTalkOverSensitivityDescription =>
      'Facilité avec laquelle la parole interrompt une réponse. Augmentez-la si l\'interruption ne fonctionne pas avec un micro peu sensible. Des réglages plus élevés peuvent amener l\'assistant à s\'interrompre tout seul.';

  @override
  String get settingVoiceRealtimeToolsTitle => 'Outils';

  @override
  String get settingVoiceRealtimeToolsDescription =>
      'Ce que l\'assistant peut contrôler. Home Assistant utilise son intégration MCP Server et les entités exposées à Assist.';

  @override
  String get settingVoiceRealtimeMcpUrlTitle => 'URL du serveur MCP';

  @override
  String get settingVoiceRealtimeMcpUrlDescription =>
      'L\'adresse Streamable HTTP du serveur.';

  @override
  String get settingVoiceRealtimeMcpTokenTitle => 'Jeton MCP';

  @override
  String get settingVoiceRealtimeMcpTokenDescription =>
      'Envoyé comme jeton bearer. Laissez vide quand le serveur n\'en a pas besoin.';

  @override
  String get voiceRealtimeMcpMissing =>
      'Ajoutez l\'intégration MCP Server dans Home Assistant pour contrôler votre maison.';

  @override
  String get voiceRealtimeNotValidated => 'Non validé';

  @override
  String voiceRealtimeOption(String provider) {
    return '$provider temps réel';
  }

  @override
  String voiceRealtimeConnectFailed(String error) {
    return 'Connexion impossible : $error';
  }

  @override
  String voiceRealtimeToolsUnavailable(String problem) {
    return 'Connecté, mais les outils Home Assistant sont indisponibles : $problem';
  }

  @override
  String get settingVoiceRealtimeModelDescription =>
      'Le modèle de parole à parole qui répond.';

  @override
  String get settingVoiceRealtimeVoiceDescription => 'La voix de l\'assistant.';

  @override
  String get voiceRealtimeProviders => 'Fournisseurs';

  @override
  String get voiceRealtimeConfigure => 'Configurer';

  @override
  String get voiceRealtimeSaveValidate => 'Enregistrer et valider';

  @override
  String get voiceRealtimeNotConfigured => 'Non configuré';

  @override
  String get voiceRealtimeValidated => 'Connexion validée';

  @override
  String get voiceDisconnected => 'Home Assistant non connecté';

  @override
  String get voiceValidate =>
      'Validez d\'abord la connexion dans Configuration Home Assistant.';

  @override
  String get voiceChecking => 'Recherche de Voice Satellite…';

  @override
  String get voiceMissing =>
      'Voice Satellite n\'est pas installé dans Home Assistant';

  @override
  String get voiceInstallHelp =>
      'Voice Satellite transforme ce kiosque en un assistant vocal mains libres complet pour Home Assistant : détection du mot de réveil, conversations, minuteurs et annonces, directement sur le tableau de bord.\n\nIl est disponible dans le dépôt HACS par défaut. Installez-le sur votre instance Home Assistant, puis revenez ici.';

  @override
  String get voiceLearnMore => 'En savoir plus sur ';

  @override
  String get voiceGithub => 'Voice Satellite sur Github';

  @override
  String get voiceHacs => 'Ouvrir le dépôt HACS';

  @override
  String get voiceLoading => 'Chargement des contrôles Voice Satellite…';

  @override
  String get voiceTester => 'Testeur de mot de réveil';

  @override
  String get voiceTesterHelp =>
      'Observez en temps réel ce que le moteur entend et évalue, pour comprendre pourquoi le mot de réveil se déclenche ou non.';

  @override
  String get voiceTesterSearch =>
      'Un aperçu en direct de ce que le moteur entend et évalue.';

  @override
  String get voiceTesterWaiting => 'En attente de Voice Satellite';

  @override
  String voiceStopWordNamed(String word) {
    return '$word (mot d\'arrêt)';
  }

  @override
  String get voiceScore => 'Score';

  @override
  String get voiceThreshold => 'Seuil';

  @override
  String get voiceHits => 'Détections';

  @override
  String get voiceNearMisses => 'Presque déclenchés';

  @override
  String get voicePeak => 'Pic';

  @override
  String get voiceMicLevel => 'Niveau du micro';

  @override
  String get voiceChunkProcessing => 'Traitement des blocs (min / moy / max)';

  @override
  String get voiceLog => 'Journal';

  @override
  String get voiceLogEmpty =>
      'Les détections et les presque déclenchés apparaîtront ici.';

  @override
  String get voiceLogHit => 'DÉTECTÉ';

  @override
  String get voiceLogNear => 'proche';

  @override
  String get voiceLogScore => 'score';

  @override
  String get voiceLogDecoded => 'décodé';

  @override
  String get voiceLogDistance => 'dist';

  @override
  String get voiceLogConfidence => 'conf';

  @override
  String get voiceTesterPlayRecent => 'Écouter les 10 dernières secondes';

  @override
  String get settingTimersDisplayTitle => 'Affichage des minuteurs';

  @override
  String get settingTimersDisplayDescription =>
      'La façon dont les minuteurs s\'affichent à l\'écran. Avec Audio uniquement, ils sonnent et rien ne s\'affiche.';

  @override
  String get timersDisplayFullScreen => 'Vue plein écran';

  @override
  String get timersDisplayAudioOnly => 'Audio uniquement';

  @override
  String get timersPageFullScreenHint =>
      'Ouverture de la vue des minuteurs, économiseur d\'écran';

  @override
  String get timersPagePillsHint =>
      'Nom du minuteur, taille, minuteurs terminés';

  @override
  String get timersPageSharedHint =>
      'Minuteurs sur d\'autres kiosques, ceux qu\'ils partagent';

  @override
  String get timersPageEndsHint =>
      'Son, silence et fermeture, phrase prononcée';

  @override
  String get settingVoiceTimerNameInPillTitle => 'Afficher le nom du minuteur';

  @override
  String get settingVoiceTimerNameInPillDescription =>
      'Le nom à côté du temps dans une pastille.';

  @override
  String get settingVoiceTimerPillScaleTitle =>
      'Taille des pastilles de minuteur';

  @override
  String get settingVoiceTimerPillScaleDescription =>
      'La taille des pastilles de minuteur.';

  @override
  String get settingVoiceTimerAlertPillTitle =>
      'Afficher les pastilles des minuteurs terminés';

  @override
  String get settingVoiceTimerAlertPillDescription =>
      'Touchez la pastille pour arrêter l\'alerte.';

  @override
  String get settingVoiceMuteTimersTitle => 'Couper les alertes de minuteur';

  @override
  String get settingVoiceMuteTimersDescription =>
      'Affiche l\'alerte sans le son.';

  @override
  String get settingVoiceTimerNameOnAlertTitle =>
      'Afficher le nom sur l\'alerte';

  @override
  String get settingVoiceTimerNameOnAlertDescription =>
      'Le nom du minuteur sous l\'alerte.';

  @override
  String get settingVoiceTimerSpeakTitle =>
      'Parler quand un minuteur se termine';

  @override
  String get settingVoiceTimerSpeakDescription =>
      'Dit une phrase entre les sons de l\'alerte.';

  @override
  String get settingVoiceTimerPhraseTitle => 'Phrase';

  @override
  String get settingVoiceTimerPhraseDescription =>
      'Prononcée pour un minuteur sans nom.';

  @override
  String get settingVoiceTimerNamedPhraseTitle =>
      'Phrase pour les minuteurs nommés';

  @override
  String settingVoiceTimerNamedPhraseDescription(String name) {
    return '$name est remplacé par le nom du minuteur.';
  }

  @override
  String get settingVoiceTimersShareTitle => 'Partager les minuteurs';

  @override
  String get settingVoiceTimersShareDescription =>
      'Les minuteurs lancés sur ce kiosque tournent aussi sur les kiosques que vous choisissez.';

  @override
  String get settingVoiceTimersShareWithTitle => 'Partager avec';

  @override
  String get settingVoiceTimersShareWithDescription =>
      'Les kiosques qui affichent et font sonner les minuteurs de celui-ci.';

  @override
  String get settingVoiceTimersReceiveTitle =>
      'Afficher les minuteurs partagés';

  @override
  String get settingVoiceTimersReceiveDescription =>
      'Les minuteurs partagés par d\'autres kiosques s\'affichent et sonnent ici.';

  @override
  String get settingKioskAllowTimersTitle => 'Minuteurs';

  @override
  String get settingKioskAllowTimersDescription =>
      'Ouvrir la vue des minuteurs depuis le menu du kiosque.';

  @override
  String get settingsMenuTimersSummary =>
      'Vue plein écran, pastilles, minuteurs partagés';

  @override
  String get fleetTheKiosksPickedInShareWithTheTimerSound =>
      'les kiosques choisis dans Partager avec, le son du minuteur';

  @override
  String get settingTimersTtsEngineDescription =>
      'L\'entité de synthèse vocale de Home Assistant qui prononce les minuteurs.';

  @override
  String get settingTimersTtsLanguageDescription =>
      'La langue dans laquelle les minuteurs sont prononcés.';

  @override
  String get settingTimersTtsVoiceDescription =>
      'La voix qui prononce les minuteurs.';

  @override
  String get settingTimersShowBeforeEndTitle =>
      'Afficher la vue des minuteurs peu avant la fin';

  @override
  String get settingTimersShowBeforeEndDescription =>
      'Combien de temps avant la fin d\'un minuteur la vue des minuteurs s\'ouvre.';

  @override
  String get settingTimersEnabledTitle => 'Activer les minuteurs';

  @override
  String get settingTimersEnabledDescription =>
      'Réglez des minuteurs sur ce kiosque à la voix et à la main.';

  @override
  String get settingTimersShowOnStartTitle =>
      'Afficher la vue des minuteurs au démarrage d\'un minuteur';

  @override
  String get settingTimersShowOnStartDescription =>
      'Ouvre la vue des minuteurs à chaque démarrage d\'un minuteur.';

  @override
  String get settingTimersPauseScreensaverTitle =>
      'Mettre en pause l\'économiseur d\'écran tant qu\'un minuteur est en cours';

  @override
  String get settingTimersPauseScreensaverDescription =>
      'Empêche l\'économiseur d\'écran de démarrer tant que la vue des minuteurs affiche un minuteur en cours.';

  @override
  String get settingTimersViewScaleTitle => 'Taille de la vue des minuteurs';

  @override
  String get settingTimersViewScaleDescription =>
      'La taille des noms et des boutons des minuteurs dans la vue des minuteurs.';

  @override
  String get settingTimersSilenceAfterTitle => 'Silence après';

  @override
  String get settingTimersSilenceAfterDescription =>
      'Le minuteur terminé reste à l\'écran jusqu\'à ce qu\'il soit ignoré.';

  @override
  String get settingTimersDismissAfterTitle => 'Ignorer après';

  @override
  String get settingTimersDismissAfterDescription =>
      'Ignore un minuteur terminé comme si vous aviez appuyé sur Ignorer.';

  @override
  String get settingVoiceMatchPolicyDescriptionChosen =>
      'Avec Personnes choisies, la télé, les invités et tous les autres sont ignorés.';

  @override
  String get voiceMatchOptionPeople => 'Personnes choisies';

  @override
  String get settingVoiceMatchPeopleTitle => 'Personnes';

  @override
  String get settingVoiceMatchPeopleDescription =>
      'À qui ce kiosque répond. Si personne n\'est choisi, il répond à toute personne enregistrée.';

  @override
  String get voiceMatchPeopleNone => 'Toute personne enregistrée';

  @override
  String get voiceMatchPeopleSearch => 'Rechercher des personnes';

  @override
  String get voiceMatchPeopleEmpty =>
      'Personne n\'est encore enregistré dans Ground Control.';

  @override
  String get voiceMatchPeopleGone => 'N\'est plus dans Ground Control';

  @override
  String voiceMatchPeopleMissing(String names) {
    return 'Introuvable dans ce Ground Control : $names. Choisissez à nouveau.';
  }

  @override
  String get settingVoiceMatchRejectedTitleChosen => 'Voix non choisie';

  @override
  String get voiceMatchFeaturesHint => 'Recognition, Trimming et Isolation';

  @override
  String get settingVoiceMatchEnabledTitle => 'Activer Voice Match';

  @override
  String get settingVoiceMatchPolicyTitle => 'Répondre à';

  @override
  String get settingVoiceMatchRejectedDescription =>
      'Ce qui se passe quand quelqu\'un d\'autre dit le mot de réveil.';

  @override
  String get settingVoiceMatchSpeakerSensorTitle => 'Capteur de locuteur';

  @override
  String get settingVoiceMatchSpeakerSensorDescription =>
      'Ajoute à ce kiosque un capteur Speaker dans Home Assistant, pour les automatisations et les instructions d\'agent.';

  @override
  String get voiceMatchOptionAnyone => 'Tout le monde';

  @override
  String get voiceMatchOptionQuiet => 'Rester silencieux';

  @override
  String get voiceMatchOptionChime => 'Jouer le son d\'erreur';

  @override
  String get voiceMatchConnecting => 'Connexion';

  @override
  String get voiceMatchSearching => 'Recherche';

  @override
  String get voiceMatchNotReachable => 'Injoignable';

  @override
  String get voiceMatchSignInRefused => 'Connexion refusée';

  @override
  String get voiceMatchNobodyEnrolled => 'Personne n\'est encore enregistré.';

  @override
  String get voiceMatchTokenRefused =>
      'Home Assistant a refusé le jeton de ce kiosque.';

  @override
  String get settingVoiceMatchShowSpeakerTitle => 'Afficher qui parle';

  @override
  String get settingVoiceMatchShowSpeakerDescription =>
      'Le nom de la personne qui parle avant la commande sur la superposition vocale, dans sa couleur. Sur un appareil avec un anneau lumineux, l\'arc d\'écoute prend cette couleur.';

  @override
  String get settingVoiceMatchAllowEnrollTitle =>
      'Autoriser l\'enregistrement ici';

  @override
  String get voiceMatchAppHint =>
      'Personnes, enregistrement de la voix, sessions et réglages.';

  @override
  String get voiceMatchOpen => 'Ouvrir';

  @override
  String get settingVoiceMatchEnabledDescriptionCommand =>
      'Qui parle, et seulement sa voix dans la commande. Nécessite Ground Control.';

  @override
  String get settingVoiceMatchAllowEnrollDescriptionGroundControl =>
      'Permet à l\'app Ground Control d\'enregistrer la voix d\'une personne avec le micro de ce kiosque. Le kiosque affiche le texte à lire, ou l\'anneau lumineux affiche la progression.';

  @override
  String get settingVoiceMatchTrimmingTitle => 'Activer Trimming';

  @override
  String get settingVoiceMatchTrimmingDescription =>
      'Les autres voix, comme une télé ou d\'autres personnes, sont coupées entre les mots de la personne qui a dit le mot d\'activation, et la commande se termine quand elle s\'arrête.';

  @override
  String get settingVoiceMatchWakeWordVerifierTitle =>
      'Activer Wake Word Verifier';

  @override
  String get settingVoiceMatchWakeWordVerifierDescription =>
      'Le mot de réveil est vérifié un instant après le réveil du kiosque. Si autre chose l\'a réveillé, comme une voix à la télévision ou une phrase qui ressemble au mot de réveil, il cesse d\'écouter sans émettre de son. Nécessite Wake Word Verifier activé dans Ground Control.';

  @override
  String get settingVoiceMatchVerifierTrustEnrolledTitle =>
      'Faire confiance aux voix enregistrées';

  @override
  String get settingVoiceMatchVerifierTrustEnrolledDescription =>
      'Un mot de réveil prononcé avec la voix d\'une personne enregistrée passe toujours la vérification, même s\'il était peu clair. Davantage de mots de réveil prononcés par-dessus une télévision forte sont conservés. Une phrase qui ressemble seulement au mot de réveil passe aussi lorsqu\'une personne enregistrée la prononce.';

  @override
  String get settingVoiceMatchVerifierStrictnessTitle => 'Sévérité';

  @override
  String get settingVoiceMatchVerifierStrictnessDescription =>
      'À quel point une phrase doit ressembler au mot de réveil. Un réglage plus strict arrête davantage de phrases qui ressemblent seulement au mot de réveil et davantage de vrais mots de réveil prononcés peu clairement ou dans le bruit. Avec Réglage de Ground Control, la sévérité choisie dans Ground Control s\'applique.';

  @override
  String get voiceMatchOptionStrictnessGroundControl =>
      'Réglage de Ground Control';

  @override
  String get voiceMatchOptionStrictnessLenient => 'Indulgent';

  @override
  String get voiceMatchOptionStrictnessFairlyLenient => 'Plutôt indulgent';

  @override
  String get voiceMatchOptionStrictnessMedium => 'Moyen';

  @override
  String get voiceMatchOptionStrictnessFairlyStrict => 'Plutôt strict';

  @override
  String get voiceMatchOptionStrictnessStrict => 'Strict';

  @override
  String get settingVoiceMatchVerifierWaitTitle =>
      'Attendre la vérification du mot de réveil';

  @override
  String get settingVoiceMatchVerifierWaitDescription =>
      'Le mot de réveil est vérifié avant que le carillon retentisse et que la session vocale s\'affiche à l\'écran. Cela réduit les faux déclenchements du mot de réveil, mais peut ajouter un léger délai avant le début de la session vocale.';

  @override
  String get settingVoiceMatchWakeWordAlignerTitle =>
      'Activer Wake Word Aligner';

  @override
  String get settingVoiceMatchWakeWordAlignerDescription =>
      'La fin du mot de réveil, comme le \"xa\" de \"Alexa\", est retirée de la commande. Nécessite Wake Word Aligner activé dans Ground Control.';

  @override
  String get settingVoiceMatchIsolationTitle => 'Activer Isolation';

  @override
  String get settingVoiceMatchIsolationDescription =>
      'Les autres voix qui parlent par-dessus les mots de la personne qui a dit le mot d\'activation sont aussi supprimées. La commande l\'attend une fois que la personne s\'arrête. Nécessite Isolation activé dans Ground Control.';

  @override
  String get voiceWakePage => 'Mot de réveil';

  @override
  String get voiceWakeHint =>
      'Moteur, mots de réveil, sensibilité, modèles en cache';

  @override
  String get voiceWakeLabel => 'Mot de réveil';

  @override
  String get voiceWakeEngine => 'Moteur de mot de réveil';

  @override
  String get voiceWakeEngineHelp =>
      'Où la détection s\'exécute et quel moteur écoute.';

  @override
  String get voiceWake1 => 'Mot de réveil 1';

  @override
  String get voiceWake1Help => 'Le mot qui démarre une commande vocale.';

  @override
  String get voiceWake2 => 'Mot de réveil 2';

  @override
  String get voiceWake2Help =>
      'Un second mot de réveil, pris en charge par le pipeline Assist 2.';

  @override
  String get voiceSensitivity => 'Sensibilité du mot de réveil';

  @override
  String get voiceSensitivityHelp =>
      'Avec quelle facilité le mot de réveil se déclenche.';

  @override
  String get voiceNoiseGate => 'Porte de bruit du mot de réveil';

  @override
  String get voiceNoiseGateHelp =>
      'Ignorer l\'inférence locale du mot de réveil tant que la pièce est silencieuse, ce qui économise le CPU.';

  @override
  String get voiceStopInterruption => 'Interruption par mot d\'arrêt';

  @override
  String get voiceStopInterruptionHelp =>
      'Prononcez le mot d\'arrêt pour interrompre les réponses.';

  @override
  String get voiceAssignFirst =>
      'Assignez un satellite pour contrôler ces paramètres.';

  @override
  String get voiceCachedModels => 'Modèles en cache';

  @override
  String get voiceCachedModelsHelp =>
      'Retélécharger depuis Home Assistant. À utiliser après avoir republié un modèle.';

  @override
  String get voiceClearCache => 'Vider le cache';

  @override
  String get voiceClearing => 'Suppression…';

  @override
  String voiceCacheCleared(String count) {
    return 'Fichiers supprimés : $count. Nouveau téléchargement en cours.';
  }

  @override
  String voiceCacheCount(String count) {
    return 'Supprimés : $count';
  }

  @override
  String get voiceVerySensitive => 'Très sensible';

  @override
  String get voiceWakeWordPreferFp32Title =>
      'Préférer les modèles vsWakeWord fp32';

  @override
  String get voiceWakeWordPreferFp32Description =>
      'Utilise les modèles fp32 au lieu des versions int8 plus légères. Augmente l\'utilisation du CPU de 10 à 30 % pendant l\'écoute, pour éviter environ 2 % de dérive de confiance.';

  @override
  String get voiceWakeWordResumeTimeoutSecondsTitle =>
      'Délai de reprise (secondes)';

  @override
  String get voiceWakeWordResumeTimeoutSecondsDescription =>
      'Auto-réparation : reprend l\'écoute si la page n\'appelle jamais setWakeWordActive(true) après un transfert. Attend tant qu\'un échange vocal diffuse encore de l\'audio, pour ne jamais couper un long échange.';

  @override
  String get voiceSlightlySensitive => 'Légèrement sensible';

  @override
  String get voiceModeratelySensitive => 'Modérément sensible';

  @override
  String get voiceOnDevice => 'Sur l\'appareil';

  @override
  String voiceOnDeviceEngine(String engine) {
    return 'Sur l\'appareil ($engine)';
  }

  @override
  String get voiceDiagnosticsPage => 'Diagnostic du mot de réveil';

  @override
  String get voiceDiagnosticsHint =>
      'Déclenchements récents et presque déclenchés avec extraits audio';

  @override
  String get voiceDiagnosticsTitle => 'Activer le diagnostic du mot de réveil';

  @override
  String get voiceDiagnosticsDescription =>
      'Enregistre les 10 derniers déclenchements et presque déclenchés du mot de réveil avec leurs scores et un extrait audio de 3 secondes pour chacun. Désactiver cette option les supprime.';

  @override
  String get voiceDiagnosticsEmpty =>
      'Aucun déclenchement du mot de réveil enregistré pour l\'instant.';

  @override
  String get voiceDiagnosticsActivations => 'Déclenchements';

  @override
  String get voiceDiagnosticsNoNearMisses =>
      'Aucun presque déclenché enregistré pour l\'instant.';

  @override
  String get voiceDiagnosticsPeakLevel => 'Niveau de crête';

  @override
  String get voiceDiagnosticsAverageLevel => 'Niveau moyen';

  @override
  String get voiceDiagnosticsClipped => 'Saturé';

  @override
  String get voiceDiagnosticsHeard => 'Entendu';

  @override
  String get voiceWake2HelpNative =>
      'Un second mot de réveil, auquel répond l\'Assistant 2.';

  @override
  String get voiceCustomModels => 'Modèles personnalisés';

  @override
  String get voiceCustomNone => 'Aucun modèle personnalisé pour l\'instant.';

  @override
  String get voiceCustomManaged =>
      'Le meneur de la flotte gère les modèles personnalisés de ce kiosque.';

  @override
  String get voiceCustomAdd => 'Ajouter des modèles';

  @override
  String get voiceCustomAddHelp =>
      'Choisissez les fichiers d\'un ou plusieurs modèles. Ils apparaissent ci-dessus dans Mot de réveil 1 et 2.';

  @override
  String get voiceCustomDocs => 'Comment ajouter des modèles personnalisés';

  @override
  String get voiceCustomDocsHelp =>
      'Les fichiers nécessaires à chaque moteur et la provenance des modèles.';

  @override
  String get voiceCustomNotAdded => 'Les modèles n\'ont pas été ajoutés.';

  @override
  String get voiceCustomSomeNotAdded =>
      'Certains fichiers n\'ont pas été ajoutés.';

  @override
  String get voiceCustomAdded => 'Modèles ajoutés.';

  @override
  String get voiceCustomDeleteConfirm => 'Supprimer ce modèle ?';

  @override
  String get voiceCustomNotDeleted => 'Le modèle n\'a pas été supprimé.';

  @override
  String get voiceCustomOtherEngine => 'pas le moteur utilisé';

  @override
  String get settingVoiceWakeWordEngineDescription =>
      'Le moteur qui écoute. Tous les modèles sont fournis avec l\'application.';

  @override
  String get settingVoiceWakeWordSensitivityTitle =>
      'Sensibilité du mot de réveil';

  @override
  String get settingVoiceWakeWordSensitivityDescription =>
      'La facilité avec laquelle le mot de réveil se déclenche.';

  @override
  String get settingVoiceWakeWordFineTuneTitle =>
      'Réglage fin de la sensibilité';

  @override
  String get settingVoiceWakeWordFineTuneDescription =>
      'Ajuste la sensibilité du mot de réveil par petits pas. Augmentez-la si vous devez souvent répéter le mot de réveil, baissez-la s\'il se déclenche par erreur.';

  @override
  String get settingVoiceNoiseGateTitle => 'Porte de bruit du mot de réveil';

  @override
  String get settingVoiceNoiseGateDescription =>
      'Ignore la détection du mot de réveil tant que la pièce est calme, ce qui économise le processeur.';

  @override
  String get settingVoiceStopWordTitle => 'Interruption par mot d\'arrêt';

  @override
  String get settingVoiceStopWordDescription =>
      'Dites « stop » pour interrompre une réponse, une alerte de minuteur ou une annonce.';

  @override
  String get settingVoiceStopWordFineTuneTitle =>
      'Réglage fin de la sensibilité du mot d\'arrêt';

  @override
  String get settingVoiceStopWordFineTuneDescription =>
      'Ajuste la sensibilité du mot d\'arrêt par petits pas. Augmentez-la si vous devez souvent répéter « stop », baissez-la si les réponses s\'arrêtent par erreur.';

  @override
  String get settingVoiceWakeArbitrationTitle =>
      'Activer l\'arbitrage du mot de réveil';

  @override
  String get settingVoiceWakeArbitrationDescription =>
      'Quand plusieurs kiosques entendent le mot de réveil, le plus proche répond. Augmente la latence de détection.';

  @override
  String get settingVoiceWakeArbitrationWindowTitle => 'Fenêtre d\'arbitrage';

  @override
  String get settingVoiceWakeArbitrationWindowDescription =>
      'Durée d\'attente des autres kiosques. Augmentez-la si un kiosque plus lent perd alors qu\'il est plus proche.';

  @override
  String get settingVoiceWakeArbitrationOffsetTitle =>
      'Correction d\'arbitrage';

  @override
  String get settingVoiceWakeArbitrationOffsetDescription =>
      'S\'ajoute au niveau auquel ce kiosque a entendu le mot d\'activation. Augmentez-la si ce kiosque perd alors qu\'il est plus proche, baissez-la s\'il répond de trop loin.';

  @override
  String get voiceSectionWakeArbitration => 'Arbitrage du mot de réveil';

  @override
  String get voiceOptionSlightly => 'Peu sensible';

  @override
  String get voiceOptionModerately => 'Moyennement sensible';

  @override
  String get voiceOptionVery => 'Très sensible';

  @override
  String get voiceModelNotFileName => 'Ce n\'est pas un nom de fichier.';

  @override
  String get voiceModelBadExtension =>
      'Seuls les fichiers .json, .tflite et .onnx sont des modèles.';

  @override
  String voiceModelTooLarge(String name) {
    return '$name dépasse 64 Mo.';
  }

  @override
  String voiceModelIncomplete(String name) {
    return '$name est arrivé incomplet.';
  }

  @override
  String voiceModelBadJson(String file) {
    return '$file n\'est pas un JSON valide.';
  }

  @override
  String voiceModelNotManifest(String file) {
    return '$file n\'est pas un manifeste.';
  }

  @override
  String voiceModelMwwNeedsTflite(String file) {
    return 'Un modèle microWakeWord a aussi besoin de $file.';
  }

  @override
  String voiceModelMwwBadManifest(String file) {
    return '$file n\'est pas un manifeste microWakeWord valide.';
  }

  @override
  String voiceModelVswwNeedsOnnx(String file) {
    return 'Un modèle vsWakeWord a aussi besoin de $file.';
  }

  @override
  String voiceModelVswwBadManifest(String file) {
    return '$file n\'est pas un manifeste vsWakeWord valide.';
  }

  @override
  String voiceModelUnknownManifest(String file) {
    return '$file n\'est ni un manifeste microWakeWord ni un manifeste vsWakeWord.';
  }

  @override
  String voiceModelNoModelFile(String name) {
    return 'Aucun fichier de modèle pour $name.';
  }

  @override
  String voiceModelBothFormats(String onnx, String tflite) {
    return 'Ajoutez $onnx ou $tflite, pas les deux.';
  }

  @override
  String voiceModelNotOwwTflite(String file, String json) {
    return '$file n\'est pas un modèle openWakeWord. Un modèle microWakeWord a aussi besoin de son $json.';
  }

  @override
  String get voiceModelNotTflite => 'Ce n\'est pas un modèle TFLite.';

  @override
  String get voiceModelNotOnnx => 'Ce n\'est pas un modèle ONNX.';

  @override
  String get voiceModelNotOww => 'Ce n\'est pas un modèle openWakeWord.';

  @override
  String get voiceModelOwwWindow =>
      'Ce n\'est pas un modèle openWakeWord : il n\'accepte pas la fenêtre d\'embeddings de 16 x 96.';

  @override
  String voiceModelNoLoad(String error) {
    return 'Le modèle ne se charge pas : $error';
  }

  @override
  String get settingVoiceAmazonLocaleTitle => 'Langue du mot de réveil';

  @override
  String get settingVoiceAmazonLocaleDescription =>
      'La langue des modèles de mots de réveil d\'Amazon. Les sélecteurs de mot de réveil proposent les mots de réveil de cette langue.';

  @override
  String get settingDisableCacheTitle => 'Désactiver le cache';

  @override
  String get settingDisableCacheDescription =>
      'Toujours récupérer depuis le réseau et abandonner les données de page en cache au chargement, afin qu\'un tableau de bord redéployé soit toujours à jour. Lent ; à considérer comme un outil de développement.';

  @override
  String get settingAllowMixedContentTitle => 'Autoriser le contenu mixte';

  @override
  String get settingAllowMixedContentDescription =>
      'Laisser les pages HTTPS charger des ressources HTTP non sécurisées. Utile quand un tableau de bord https:// affiché par Home Assistant contient du contenu http:// non sécurisé.';

  @override
  String get settingIgnoreSslErrorsTitle => 'Ignorer les erreurs SSL';

  @override
  String get settingIgnoreSslErrorsDescription =>
      'Accepter les certificats non fiables ou auto-signés. À n\'utiliser que sur votre propre réseau, car cela désactive la vérification des certificats.';

  @override
  String get settingBrowserUserAgentTitle => 'Agent utilisateur personnalisé';

  @override
  String get settingBrowserUserAgentDescription =>
      'Envoyé aux sites web à la place de l\'agent utilisateur par défaut. Laissez vide pour utiliser celui par défaut.';

  @override
  String get webGeolocationSection => 'Géolocalisation HTML5';

  @override
  String get settingWebGeolocationTitle =>
      'Activer l\'accès à la géolocalisation';

  @override
  String get settingWebGeolocationDescription =>
      'Permet aux pages de lire la position de l\'appareil, par exemple pour un radar météo ou une carte. Seules les pages chargées en HTTPS peuvent la demander.';

  @override
  String get webGeolocationPermissionHeld =>
      'Les pages peuvent lire la position de l\'appareil.';

  @override
  String get webGeolocationPermissionMissing =>
      'Sans cette autorisation, les pages ne peuvent pas lire la position de l\'appareil.';

  @override
  String get settingAutoReloadOnErrorTitle =>
      'Rechargement automatique en cas d\'erreur';

  @override
  String get settingAutoReloadOnErrorDescription =>
      'Se rétablir automatiquement après les échecs de page et les plantages de l\'application.';

  @override
  String get settingPullToRefreshTitle =>
      'Activer l\'actualisation par glissement';

  @override
  String get settingPullToRefreshDescription =>
      'Tirez vers le bas depuis le haut de la page pour la recharger. Désactivé par défaut : sur un tableau de bord qui défile, il est facile de déclencher l\'actualisation par erreur.';

  @override
  String get settingPullToRefreshClearCacheTitle =>
      'Vider le cache lors de l\'actualisation par glissement';

  @override
  String get settingPullToRefreshClearCacheDescription =>
      'Ce geste vide aussi le cache web et les modèles de mot de réveil avant le rechargement, pour que tout revienne à jour. La connexion et les données de page enregistrées sont conservées.';

  @override
  String get settingBrowserRenderScaleTitle => 'Échelle de rendu';

  @override
  String get settingBrowserRenderScaleDescription =>
      'Dessine les tableaux de bord et les pages web à une résolution plus faible, puis les agrandit pour remplir l\'écran. Les valeurs basses réduisent la charge du GPU et la chaleur sur les écrans haute résolution et rendent le texte moins net. Un changement recharge la page.';

  @override
  String get settingBrowserZoomTitle => 'Niveau de zoom';

  @override
  String get settingBrowserZoomDescription =>
      'Met à l\'échelle la page entière. Au-dessus de 1x pour les tablettes murales vues de loin ; en dessous de 1x pour faire tenir plus de tableau de bord sur un petit écran.';

  @override
  String get settingPinchToZoomTitle => 'Activer le zoom par pincement';

  @override
  String get settingPinchToZoomDescription =>
      'Zoomer la page avec un pincement à deux doigts. Désactivé par défaut afin qu\'un tableau de bord de kiosque reste stable malgré les touches accidentelles.';

  @override
  String get settingDisableScrollingTitle => 'Désactiver le défilement';

  @override
  String get settingDisableScrollingDescription =>
      'Verrouiller la page en place pour qu\'elle ne puisse défiler dans aucune direction. Les appuis et boutons continuent de fonctionner.';

  @override
  String get browserCrashPermissionHelp =>
      'Sans cela, le kiosque ne peut pas revenir après un plantage.';

  @override
  String get browserCrashPermissionMissing =>
      'Autorisation « Affichage par-dessus d\'autres applications » manquante';

  @override
  String get browserCrashPermissionRemoteHelp =>
      'Sans elle, le kiosque ne peut pas revenir de lui-même après un plantage. L\'écran d\'autorisation apparaît sur la tablette.';

  @override
  String get settingBrowserInjectJsTitle =>
      'Injecter du JavaScript sur le tableau de bord HA';

  @override
  String get settingBrowserInjectJsDescription =>
      'Exécuter ce code JavaScript après chaque chargement de la page du tableau de bord. Utile pour masquer des éléments gênants ou ajuster un tableau de bord que vous ne contrôlez pas.';

  @override
  String get settingBrowserInjectJsExternalTitle =>
      'Injecter du JavaScript sur les pages externes';

  @override
  String get settingBrowserInjectJsExternalDescription =>
      'Exécuter ce code JavaScript après le chargement de chaque page externe : pages ouvertes par un lien du tableau de bord, pages de rotation du tableau de bord et économiseur d\'écran de site web. La page Music Assistant n\'est pas concernée.';

  @override
  String get browserInjectJsPlaceholder =>
      '// Exemple : masquer un élément gênant\ndocument.querySelector(\'#banner\').style.display = \'none\';';

  @override
  String get browserInjectJsExternalPlaceholder =>
      '// Exemple : zoomer un site qui ignore le niveau de zoom du tableau de bord\ndocument.documentElement.style.zoom = \'1.25\';';

  @override
  String get urlFilterTitle => 'Filtre d\'URL';

  @override
  String get urlFilterHint =>
      'Bloquer ou autoriser des pages par modèle d\'adresse ou expression régulière';

  @override
  String get urlFilterIntroTitle => 'Choisir quelles pages s\'ouvrent';

  @override
  String get urlFilterIntroSub =>
      'Les liens ou pages correspondant à une règle Bloquer ne se chargent pas. Ajoutez une règle Autoriser uniquement pour ne charger que les pages correspondantes.';

  @override
  String get urlFilterAdd => 'Ajouter une règle';

  @override
  String get urlFilterAddTitle => 'Ajouter une règle de filtre';

  @override
  String get urlFilterEditTitle => 'Modifier la règle de filtre';

  @override
  String get urlFilterName => 'Nom';

  @override
  String get urlFilterPattern => 'Modèle';

  @override
  String get urlFilterPatternWildcardHint =>
      'Utilisez * pour correspondre à n\'importe quoi. Un modèle commençant par / correspond au chemin sur n\'importe quel serveur, comme /history*.';

  @override
  String get urlFilterPatternRegexHint =>
      'Une expression régulière recherchée n\'importe où dans l\'adresse, sans tenir compte de la casse.';

  @override
  String get urlFilterType => 'Type de modèle';

  @override
  String get urlFilterTypeWildcard => 'Caractère générique';

  @override
  String get urlFilterTypeRegex => 'Expression régulière';

  @override
  String get urlFilterAction => 'Action';

  @override
  String get urlFilterActionBlock => 'Bloquer';

  @override
  String get urlFilterActionAllow => 'Autoriser uniquement';

  @override
  String get urlFilterActionAllowHint =>
      'Là où cette règle s\'applique, seules les pages correspondant à une règle Autoriser uniquement se chargent. La connexion à Home Assistant et le tableau de bord de démarrage se chargent toujours.';

  @override
  String get urlFilterScope => 'S\'applique à';

  @override
  String get urlFilterScopeAll => 'Tableau de bord et pages externes';

  @override
  String get urlFilterScopeDashboard => 'Tableau de bord';

  @override
  String get urlFilterScopeExternal => 'Pages externes';

  @override
  String get urlFilterScopeHint =>
      'Les pages externes sont les liens ouverts depuis le tableau de bord et les pages de rotation du tableau de bord.';

  @override
  String get urlFilterErrorName => 'Saisissez un nom.';

  @override
  String get urlFilterErrorPattern => 'Saisissez un modèle.';

  @override
  String get urlFilterErrorRegex =>
      'Cette expression régulière n\'est pas valide.';

  @override
  String get urlFilterBlocked => 'Page bloquée';

  @override
  String get urlFilterNotAllowed => 'Ne fait pas partie des pages autorisées';

  @override
  String get settingBrowserUrlFilterNoticeTitle =>
      'Afficher un avis de page bloquée';

  @override
  String get settingBrowserUrlFilterNoticeDescription =>
      'Afficher un court avis avec le nom de la règle lorsqu\'une page est bloquée.';

  @override
  String get setupConnectHeading => 'Connexion à Home Assistant';

  @override
  String get setupConnectLead =>
      'L\'URL de base de votre instance et un jeton d\'accès de longue durée, créé dans votre profil HA → Sécurité → Jetons d\'accès de longue durée.';

  @override
  String get setupBaseUrl => 'URL de base de Home Assistant';

  @override
  String get setupToken => 'Jeton d\'accès de longue durée';

  @override
  String get setupScanQr => 'Scanner le code QR';

  @override
  String get setupInvalidToken => 'Jeton d\'accès invalide';

  @override
  String get setupInvalidTokenHelp =>
      'Home Assistant a rejeté ce jeton. Dans Home Assistant, ouvrez votre profil → Sécurité → Jetons d\'accès de longue durée, créez un nouveau jeton et copiez sa valeur complète.';

  @override
  String get setupUnreachable => 'Impossible de joindre Home Assistant';

  @override
  String get setupUnreachableHelp =>
      'Aucune réponse de cette adresse. Vérifiez que l\'URL est correcte et que cet appareil se trouve sur le même réseau que votre serveur Home Assistant.';

  @override
  String get setupUnexpectedResponseHelp =>
      'Un serveur a répondu, mais il ne semble pas s\'agir de Home Assistant. Vérifiez que l\'URL correspond à l\'adresse de base de votre Home Assistant, par exemple https://homeassistant.local:8123.';

  @override
  String get setupCannotConnect => 'Connexion impossible';

  @override
  String get setupCameraPermission => 'Autorisation de la caméra requise';

  @override
  String get setupCameraBlocked =>
      'Autorisez la caméra pour Kiosk Satellite dans les paramètres Android pour scanner le code QR.';

  @override
  String get setupCameraAllow => 'Autorisez la caméra pour scanner le code QR.';

  @override
  String get setupEnterBaseUrl =>
      'Saisissez l\'URL de base de votre Home Assistant';

  @override
  String get setupInvalidBaseUrl => 'URL de base invalide';

  @override
  String get setupBaseUrlHelp =>
      'C\'est l\'adresse que vous utilisez pour ouvrir Home Assistant, par exemple https://homeassistant.local:8123.';

  @override
  String get setupEnterToken => 'Saisissez un jeton d\'accès de longue durée';

  @override
  String get setupEnterTokenHelp =>
      'Dans Home Assistant, ouvrez votre profil → Sécurité → Jetons d\'accès de longue durée pour en créer un.';

  @override
  String get setupValidateContinue => 'Valider et continuer';

  @override
  String setupUnexpectedResponse(String error) {
    return 'Réponse inattendue ($error)';
  }

  @override
  String get baseUrlInvalid =>
      'Saisissez une URL valide, par exemple https://homeassistant.local:8123';

  @override
  String get baseUrlPath =>
      'Saisissez uniquement l\'URL de base, sans chemin de tableau de bord. Exemple : https://homeassistant.local:8123';

  @override
  String get baseUrlQuery =>
      'Saisissez uniquement l\'URL de base, sans rien après le port. Exemple : https://homeassistant.local:8123';

  @override
  String get setupChooseDashboard => 'Choisir un tableau de bord';

  @override
  String get setupDashboardHelp =>
      'C\'est ce que le kiosque affichera à son démarrage.';

  @override
  String get setupSelectDashboard => 'Sélectionner un tableau de bord';

  @override
  String get setupSelectDashboardHelp =>
      'Choisissez le tableau de bord que le kiosque affichera. Vous pourrez le modifier plus tard dans Paramètres.';

  @override
  String get setupHeadlessGrants =>
      'Cet appareil n\'a pas d\'écran, Android ne peut donc pas les demander dessus. Accordez chacune par adb, puis terminez ici.';

  @override
  String get setupWelcome => 'Bienvenue';

  @override
  String get setupConnect => 'Connexion';

  @override
  String get setupConnectSummary => 'URL et jeton Home Assistant';

  @override
  String get setupDashboard => 'Tableau de bord';

  @override
  String get setupDashboardSummary => 'Ce que le kiosque affiche';

  @override
  String get setupRecommendedSummary => 'Paramètres recommandés';

  @override
  String get setupPermissions => 'Autorisations';

  @override
  String get setupPermissionsSummary => 'Ce dont la configuration a besoin';

  @override
  String get setupPermissionLead =>
      'Android va demander ces autorisations. Tout est demandé à l\'avance pour que le kiosque ne vous interrompe jamais par la suite.';

  @override
  String get setupRemotePermissionLead =>
      'Android les demande directement sur la tablette. Rendez-vous près de l\'appareil pour accepter les demandes, puis terminez ici.';

  @override
  String get setupMicrophoneHelp =>
      'Voice Satellite et l\'interphone ont besoin d\'accéder au microphone';

  @override
  String get setupNotificationListening =>
      'Autorise la notification permanente du Kiosk Satellite Service, qui indique ce que le service maintient actif et quand le kiosque écoute.';

  @override
  String get setupBatteryService =>
      'Autorise le Kiosk Satellite Service à s\'exécuter en arrière-plan sans être mis en pause ou arrêté.';

  @override
  String get setupOverlayBoot =>
      'Permet à Kiosk Satellite de revenir après un plantage et de se lancer au démarrage de votre appareil.';

  @override
  String get setupOverlayCrash =>
      'Permet à Kiosk Satellite de revenir à l\'écran après un plantage.';

  @override
  String get setupBrightnessHelp =>
      'Autorise Kiosk Satellite à définir la luminosité réelle de l\'écran (modifier les paramètres système).';

  @override
  String get setupScreenControl => 'Contrôle de l\'écran';

  @override
  String get setupScreenControlHelp =>
      'Autorise Kiosk Satellite à éteindre l\'écran sur demande (administrateur de l\'appareil).';

  @override
  String get setupGrantPermissions =>
      'Accorder les autorisations sur l\'appareil';

  @override
  String get setupRequestingPermissions => 'Demande en cours sur l\'appareil…';

  @override
  String get setupPermissionsRequested =>
      'Autorisations demandées sur l\'appareil';

  @override
  String get setupQrFlipCamera => 'Changer de caméra';

  @override
  String get setupQrCameraFailed => 'Impossible de démarrer la caméra.';

  @override
  String get setupQrTitle => 'Scanner le code QR du jeton';

  @override
  String get setupQrHelp =>
      'Il apparaît à côté d\'un jeton nouvellement créé dans votre profil Home Assistant.';

  @override
  String get setupQrFlashOff => 'Éteindre la lampe torche';

  @override
  String get setupQrFlashOn => 'Allumer la lampe torche';

  @override
  String get setupQrScreenLightOff => 'Éteindre l’éclairage de l’écran';

  @override
  String get setupQrScreenLightOn => 'Allumer l’éclairage de l’écran';

  @override
  String get setupPasswordFirst =>
      'Définissez d\'abord le mot de passe d\'administration';

  @override
  String get setupPasswordBeforeImport =>
      'Saisissez un mot de passe d\'administration ci-dessus (4 caractères minimum), puis importez la sauvegarde.';

  @override
  String get setupPasswordFailed => 'Impossible de définir le mot de passe';

  @override
  String get setupPasswordExists => 'Un mot de passe est déjà défini';

  @override
  String get setupPasswordExistsHelp =>
      'Connectez-vous avec le mot de passe défini sur la tablette pour continuer ici. Rechargement…';

  @override
  String get setupNotBackup => 'Ce n\'est pas un fichier de sauvegarde';

  @override
  String get setupInvalidBackupHelp =>
      'Ce fichier n\'est pas un JSON valide. Exportez une configuration depuis les Paramètres d\'un Kiosk Satellite déjà configuré, ou depuis son administration à distance.';

  @override
  String get setupWrongBackupKind =>
      'Exportez une configuration depuis l\'onglet Paramètres d\'un Kiosk Satellite déjà configuré.';

  @override
  String get setupImportFailedHelp => 'Le fichier n\'a pas pu être appliqué.';

  @override
  String get setupBackupNoDashboard =>
      'La sauvegarde ne contient pas de tableau de bord';

  @override
  String get setupBackupNoDashboardHelp =>
      'Les paramètres ont été appliqués, mais cette sauvegarde a été faite avant la configuration de son appareil : il n\'y a donc aucun tableau de bord à afficher. Poursuivez l\'assistant pour en choisir un.';

  @override
  String get setupImporting => 'Importation…';

  @override
  String get setupRemoteRestoreHelp =>
      'Importez une configuration exportée depuis Kiosk Satellite et passez le reste de cet assistant.';

  @override
  String get setupFinishOnDevice => 'Terminer sur l\'appareil';

  @override
  String get setupFinishOnDeviceHelp =>
      'La configuration a été importée. Répondez aux demandes d\'autorisation sur l\'écran de la tablette ; cette page continue automatiquement lorsque le tableau de bord se charge.';

  @override
  String get setupBackupObject => 'La sauvegarde doit contenir un objet JSON.';

  @override
  String get setupBackupKind =>
      'Ce n\'est pas un fichier de configuration Kiosk Satellite.';

  @override
  String get setupBackupSettings =>
      'La sauvegarde ne contient aucun paramètre.';

  @override
  String get setupServiceHelp =>
      'Maintient l\'application active lorsque l\'écran est éteint ou qu\'une autre application est au premier plan, afin que la connexion Home Assistant et d\'autres fonctionnalités comme la détection de mouvement et le proxy Bluetooth restent actives. Les autorisations ci-dessous sont facultatives mais recommandées : chacune l\'aide à survivre à l\'extinction de l\'écran.';

  @override
  String get setupBatteryMissing =>
      'Android peut mettre l\'application en pause lorsque l\'écran est éteint, ce qui coupe du même coup la connexion Home Assistant.';

  @override
  String get setupOverlayMissing =>
      'Sans cela, le service ne peut pas relancer le kiosque après un plantage.';

  @override
  String get setupVoiceDetected => 'Voice Satellite détecté';

  @override
  String get setupVoiceHelp =>
      'Cette instance Home Assistant exécute l\'intégration Voice Satellite. Choisissez le satellite que représente ce kiosque, puis vérifiez ses paramètres. Tout peut être modifié plus tard.';

  @override
  String get setupNoSatellites => 'Aucun satellite trouvé';

  @override
  String get setupNoSatellitesHelp =>
      'Ajoutez un satellite d\'assistance dans l\'intégration Voice Satellite, ou continuez sans satellite et choisissez-en un plus tard sur le tableau de bord.';

  @override
  String get setupNewSatelliteHelp =>
      'S\'il s\'agit d\'un nouvel appareil, créez d\'abord une nouvelle entité satellite dans Home Assistant. Paramètres → Appareils et services → Voice Satellite → Ajouter une entrée. IMPORTANT : deux appareils ne peuvent pas partager la même entité.';

  @override
  String get setupApplyRecommended =>
      'Appliquer tous les paramètres recommandés';

  @override
  String get setupRecommendedHelp =>
      'Les paramètres optimaux pour une intégration et un fonctionnement complets de Voice Satellite.';

  @override
  String get setupVoiceRequired => 'Requis par Voice Satellite';

  @override
  String get setupMicrophoneAccess => 'Accès au microphone';

  @override
  String get setupNativeWakeWord => 'Détection native du mot de réveil';

  @override
  String get setupPullRefresh => 'Actualisation par glissement';

  @override
  String get setupAutoplay => 'Lecture automatique de l\'audio et de la vidéo';

  @override
  String get setupVoiceSkipped => 'Non installé, ignoré';

  @override
  String get setupVoiceLead =>
      'Transformez ce kiosque en assistant vocal pour Home Assistant. Tout peut être modifié plus tard.';

  @override
  String get setupVoiceAddAgainHint =>
      'Après la configuration, ajoutez ce kiosque dans Home Assistant sous Paramètres, Appareils et services, où il apparaît comme découvert. Si Home Assistant le connaissait déjà, il y demande la nouvelle Clé de chiffrement de la page ESPHome.';

  @override
  String get setupRecommendedWall => 'Les réglages adaptés à un kiosque mural.';

  @override
  String get setupVoiceFound => 'Intégration Voice Satellite trouvée';

  @override
  String get setupVoiceFoundHelp =>
      'Voice Satellite fonctionne désormais dans Kiosk Satellite. Migrez pour conserver les mots de réveil, l\'assistant et l\'apparence de l\'un des satellites de l\'intégration au lieu de repartir de zéro.';

  @override
  String get setupVoiceMigrated =>
      'Migré depuis l\'intégration Voice Satellite';

  @override
  String get setupVoiceMigratedHelp =>
      'Ce kiosque reprend les réglages de son satellite.';

  @override
  String get setupVoicePipelineHelp =>
      'Le pipeline Assist qui répond au mot de réveil.';

  @override
  String get setupVoiceEngineHelp => 'Le moteur qui écoute le mot de réveil.';

  @override
  String get setupRemoteHeading => 'Administration à distance';

  @override
  String get setupTitle => 'Configurer\nKiosk Satellite';

  @override
  String get setupWelcomeLead =>
      'Transformez cette tablette en kiosque Home Assistant. La configuration prend quelques minutes et cet assistant vous guide à chaque étape.';

  @override
  String get setupDeviceName => 'Nom de l\'appareil';

  @override
  String get setupDeviceNameHelp =>
      'Le nom de ce kiosque dans Home Assistant, dans l\'administration à distance et sur le réseau. Modifiable à tout moment dans Paramètres, Appareil.';

  @override
  String get setupEnableRemote => 'Activer l\'administration à distance';

  @override
  String get setupEnableRemoteHelp =>
      'Continuez à gérer ce kiosque depuis un navigateur web après la configuration, où coller le jeton d\'accès Home Assistant est bien plus simple.';

  @override
  String get setupRemotePassword => 'Mot de passe d\'administration à distance';

  @override
  String get setupRestoreHeading => 'Restaurer une sauvegarde';

  @override
  String get setupRestore => 'Restaurer depuis un fichier de configuration';

  @override
  String get setupRestoreHelp =>
      'Importez une configuration exportée depuis Kiosk Satellite et passez le reste de cet assistant. Les paramètres, le tableau de bord et la connexion sont inclus.';

  @override
  String get setupServicePermissions => 'Autorisations de service recommandées';

  @override
  String get setupPasswordShort => 'Mot de passe trop court';

  @override
  String get setupPasswordMinimum => 'Utilisez au moins 4 caractères.';

  @override
  String setupRemoteAddress(String address) {
    return 'Vous pouvez poursuivre cette configuration à distance depuis un navigateur web à l\'adresse $address, que l\'interrupteur ci-dessus soit activé ou non.';
  }

  @override
  String get remoteWelcomeTitle => 'Bienvenue dans Kiosk Satellite';

  @override
  String get remoteWelcomePassword =>
      'Cette tablette attend d\'être configurée. Protégez d\'abord cette administration à distance avec un mot de passe.';

  @override
  String get remoteWelcomeReady =>
      'Cette tablette attend d\'être configurée. Le mot de passe d\'administration à distance est déjà défini ; saisissez-en un nouveau ici pour le modifier.';

  @override
  String get remoteInitialPassword =>
      'Mot de passe d\'administration (4 caractères min.)';

  @override
  String get remoteNewPassword =>
      'Nouveau mot de passe d\'administration (laisser vide pour conserver l\'actuel)';

  @override
  String get intercomBuiltinRing => 'Sonnerie intégrée';

  @override
  String get intercomBuiltinChime => 'Carillon intégré';

  @override
  String intercomMissingFile(String file) {
    return '$file (manquant)';
  }

  @override
  String get intercomAddSound => 'Ajouter un son';

  @override
  String get intercomCopySoundHelp =>
      'Copier un fichier audio depuis cet appareil vers le dossier des sons.';

  @override
  String get intercomUploadSoundHelp =>
      'Envoyer un fichier audio depuis cet ordinateur vers le dossier des sons.';

  @override
  String get intercomUpload => 'Envoyer';

  @override
  String get intercomUploading => 'Envoi…';

  @override
  String get intercomUnsupportedSound => 'Son non pris en charge';

  @override
  String get intercomChooseSound =>
      'Son non pris en charge : choisissez un fichier MP3, OGG, WAV, FLAC, M4A ou AAC.';

  @override
  String get intercomCopyFailed => 'Impossible de copier le fichier';

  @override
  String intercomUploadFailed(String error) {
    return 'Échec de l\'envoi : $error';
  }

  @override
  String intercomSaveFailed(String error) {
    return 'Non enregistré : $error';
  }

  @override
  String get intercomSoundFilename =>
      'Saisissez un nom de fichier, pas un chemin.';

  @override
  String get intercomSoundFormats =>
      'Choisissez un fichier MP3, OGG, WAV, FLAC, M4A ou AAC.';

  @override
  String voiceMatchEnrollTitle(String name) {
    return 'Enregistrement de $name';
  }

  @override
  String get voiceMatchEnrollStarting => 'Préparation…';

  @override
  String get voiceMatchEnrollReading => 'Lisez ceci à voix haute';

  @override
  String voiceMatchEnrollSeconds(String seconds, String target) {
    return '$seconds sur $target s';
  }

  @override
  String get voiceMatchEnrollOtherVoice =>
      'Une autre voix parle. Ce passage est écarté.';

  @override
  String get voiceMatchEnrollSaving => 'Sauvegarde…';

  @override
  String get voiceMatchEnrollStop => 'Arrêter';

  @override
  String get voiceMatchEnrollTipWalk => 'Marchez lentement dans la pièce';

  @override
  String get voiceMatchEnrollTipTurn => 'Tournez-vous de temps en temps';

  @override
  String get voiceMatchEnrollTipTalk => 'Parlez comme pour donner une commande';

  @override
  String voiceMatchEnrollDone(String name) {
    return 'La voix de $name est enregistrée';
  }

  @override
  String voiceMatchEnrollDoneDetail(String seconds) {
    return '$seconds s de voix ajoutées.';
  }

  @override
  String get voiceMatchEnrollFailed => 'Rien n\'a été sauvegardé';

  @override
  String get voiceMatchEnrollTooShort =>
      'Trop peu de voix pour sauvegarder. Lisez au moins 10 secondes.';

  @override
  String get voiceMatchEnrollLost => 'La connexion à Voice Match a été perdue.';

  @override
  String get voiceMatchEnrollNoMic => 'Le micro n\'est pas disponible.';

  @override
  String get voiceMatchEnrollStopped => 'Arrêté avant tout enregistrement.';

  @override
  String get voiceMatchEnrollPassage1 => 'Allume les lumières de la cuisine.';

  @override
  String get voiceMatchEnrollPassage2 => 'Mets un minuteur de dix minutes.';

  @override
  String get voiceMatchEnrollPassage3 => 'Quel temps fera-t-il demain ?';

  @override
  String get voiceMatchEnrollPassage4 =>
      'Ajoute du lait et des œufs à la liste de courses.';

  @override
  String get voiceMatchEnrollPassage5 =>
      'Mets de la musique douce dans le salon.';

  @override
  String get voiceMatchEnrollPassage6 =>
      'Le matin était froid, alors nous sommes restés à l\'intérieur et avons fait des crêpes.';

  @override
  String get voiceMatchEnrollPassage7 =>
      'Plus tard, nous avons marché jusqu\'au parc et regardé les chiens se poursuivre dans l\'herbe.';

  @override
  String get voiceMatchEnrollPassage8 =>
      'Le soir, le vent s\'est levé et nous avons allumé un feu.';

  @override
  String get voiceMatchEnrollPassage9 =>
      'Éteins toutes les lumières du rez-de-chaussée.';

  @override
  String get voiceMatchEnrollPassage10 => 'Quelle heure est-il à Tokyo ?';

  @override
  String get voiceMatchEnrollPassage11 =>
      'Rappelle-moi d\'appeler le dentiste lundi.';

  @override
  String get voiceMatchEnrollPassage12 =>
      'Combien de temps faut-il pour aller à l\'aéroport en voiture ?';

  @override
  String get voiceMatchEnrollPassage13 => 'Mets la musique en pause.';

  @override
  String get voiceMatchEnrollPassage14 => 'Bonne nuit.';

  @override
  String get voiceNoticeError => 'Erreur Voice Satellite';

  @override
  String get voiceNoticeWarning => 'Avertissement Voice Satellite';

  @override
  String get voiceNoticeNotice => 'Avis Voice Satellite';

  @override
  String get voiceNoticeTts => 'Synthèse vocale';

  @override
  String get voiceNoticeAssistPipeline => 'Pipeline Assist';

  @override
  String voiceNoticePipeline(String name) {
    return 'Pipeline « $name »';
  }

  @override
  String get voiceNoticeMicUnavailable =>
      'Le microphone n\'est pas disponible.';

  @override
  String get voiceNoticeNotConnected =>
      'Home Assistant n\'est pas connecté à ce kiosque.';

  @override
  String get voiceNoticeConnectionLost =>
      'Connexion à Home Assistant perdue. Reconnexion automatique.';

  @override
  String get voiceNoticePlayback =>
      'Impossible de lire l\'audio sur l\'appareil.';

  @override
  String get voiceNoticeWatchdog =>
      'Aucune réponse de Home Assistant après la fin de votre phrase. Le pipeline est peut-être bloqué.';

  @override
  String get voiceNoticeRefused =>
      'Home Assistant n\'a pas pu démarrer l\'assistant.';

  @override
  String get voiceNoticeUnexpected =>
      'Une erreur inattendue s\'est produite dans le pipeline.';

  @override
  String get voiceNoticeMicBlocked =>
      'L\'accès au microphone est bloqué. Autorisez-le pour Kiosk Satellite dans les paramètres Android.';

  @override
  String get voiceNoticeMicDeclined =>
      'L\'accès au microphone a été refusé, le mot de réveil ne peut donc pas être entendu.';

  @override
  String get voiceNoticeMicLost => 'Le microphone a cessé de fonctionner.';

  @override
  String get voiceNoticeModels =>
      'Impossible de charger les modèles de mot de réveil.';

  @override
  String get voiceNoticeCrashed =>
      'Le détecteur du mot de réveil plantait sans cesse sur cet appareil, il a donc été arrêté.';

  @override
  String voiceFinancialOpen(String value) {
    return 'Ouverture : $value';
  }

  @override
  String voiceFinancialHigh(String value) {
    return 'Haut : $value';
  }

  @override
  String voiceFinancialLow(String value) {
    return 'Bas : $value';
  }

  @override
  String voiceFinancialHigh24h(String value) {
    return 'Haut 24 h : $value';
  }

  @override
  String voiceFinancialLow24h(String value) {
    return 'Bas 24 h : $value';
  }

  @override
  String voiceFinancialMarketCap(String value) {
    return 'Cap. boursière : $value';
  }

  @override
  String get voiceTimerDefaultName => 'Minuteur';

  @override
  String get voiceTimerDrag => 'Faites glisser pour déplacer les minuteurs';

  @override
  String get voiceTimerPauseHint =>
      'Appuyez pour mettre en pause. Appuyez deux fois pour annuler. Faites glisser pour déplacer.';

  @override
  String get voiceTimerResumeHint =>
      'Appuyez pour reprendre. Appuyez deux fois pour annuler. Faites glisser pour déplacer.';

  @override
  String get voiceTimerCancel => 'Annuler le minuteur';

  @override
  String get voiceTimerActionError =>
      'Impossible de modifier le minuteur. Vérifiez la connexion et mettez à jour Voice Satellite si nécessaire.';

  @override
  String get voiceTimerFinished => 'Minuteur terminé';

  @override
  String get voiceTimerDismissHint =>
      'Appuyez pour fermer l\'alerte du minuteur.';

  @override
  String get voiceTimersViewTitle => 'Minuteurs';

  @override
  String get voiceTimersEmpty => 'Aucun minuteur';

  @override
  String get voiceTimerPause => 'Pause';

  @override
  String get voiceTimerResume => 'Reprendre';

  @override
  String get voiceTimerDismiss => 'Ignorer';

  @override
  String get voiceTimerTimesUp => 'Temps écoulé';

  @override
  String get voiceTimerPaused => 'En pause';

  @override
  String get voiceTimersShareNone => 'Aucun kiosque choisi';

  @override
  String get voiceTimersShareEmpty =>
      'Aucun autre kiosque trouvé. Activez Gestion à distance et Trouver d\'autres kiosques sur chacun.';

  @override
  String get voiceTimersShareOffline => 'Hors ligne';

  @override
  String get timersVoiceSection => 'Minuteurs vocaux';

  @override
  String get timersVoiceManage => 'Gérer les minuteurs avec Voice Satellite';

  @override
  String get timersVoiceHint =>
      'Fonctionne sans blueprint ni agent de conversation LLM.';

  @override
  String get voiceTimersShareSearch => 'Rechercher des kiosques';

  @override
  String get voiceTimerSetATimer => 'Régler un minuteur';

  @override
  String get voiceTimerEditTimer => 'Modifier le minuteur';

  @override
  String get voiceTimerName => 'Nom';

  @override
  String get voiceTimerHours => 'Heures';

  @override
  String get voiceTimerMinutes => 'Minutes';

  @override
  String get voiceTimerSeconds => 'Secondes';

  @override
  String get voiceTimerStartFailed => 'Impossible de démarrer le minuteur.';

  @override
  String get timersManage => 'Gérer les minuteurs';

  @override
  String get voiceTimerStartUnavailable =>
      'Activez Voice Satellite sur ce kiosque pour régler des minuteurs ici.';
}
