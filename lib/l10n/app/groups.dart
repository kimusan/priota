// Priota-only texts for the groups area (things Theta's web says with an
// icon, a layout or a browser feature, which a Flutter screen must say in
// words). Theta's own texts are in lib/l10n/theta/.

import 'package:flutter/widgets.dart';

import '../l10n.dart';

class GroupsAppMessages {
  const GroupsAppMessages._({
    required this.emailAddress,
    required this.moreActions,
    required this.notifications,
    required this.favourite,
    required this.unfavourite,
    required this.writePost,
    required this.previousSections,
    required this.nextSections,
    required this.mapAttribution,
    required this.zoomIn,
    required this.zoomOut,
    required this.openDirections,
  });

  final String emailAddress;
  final String moreActions;
  final String notifications;
  final String favourite;
  final String unfavourite;
  final String writePost;
  final String previousSections;
  final String nextSections;
  final String mapAttribution;
  final String zoomIn;
  final String zoomOut;
  final String openDirections;

  static const da = GroupsAppMessages._(
    emailAddress: 'E-mailadresse',
    moreActions: 'Flere handlinger',
    notifications: 'Notifikationer',
    favourite: 'Føj til favoritter',
    unfavourite: 'Fjern fra favoritter',
    writePost: 'Skriv et opslag',
    previousSections: 'Vis forrige sektioner',
    nextSections: 'Vis næste sektioner',
    mapAttribution: '© OpenStreetMap',
    zoomIn: 'Zoom ind',
    zoomOut: 'Zoom ud',
    openDirections: 'Vis rute',
  );

  static const en = GroupsAppMessages._(
    emailAddress: 'Email address',
    moreActions: 'More actions',
    notifications: 'Notifications',
    favourite: 'Add to favourites',
    unfavourite: 'Remove from favourites',
    writePost: 'Write a post',
    previousSections: 'Show previous sections',
    nextSections: 'Show next sections',
    mapAttribution: '© OpenStreetMap',
    zoomIn: 'Zoom in',
    zoomOut: 'Zoom out',
    openDirections: 'Show route',
  );

  // Greenlandic not translated yet: Danish, as Theta does for pending texts.
  static const kl = da;

  static GroupsAppMessages forLocale(AppLocale l) => switch (l) {
    AppLocale.da => da,
    AppLocale.en => en,
    AppLocale.kl => kl,
  };

  static GroupsAppMessages of(BuildContext context) =>
      forLocale(appLocaleOf(context));
}

class GroupsExploreAppMessages {
  const GroupsExploreAppMessages._({
    required this.approx,
    required this.groupsHere,
    required this.dragToMove,
  });

  /// Before an approximate distance: "ca. 3,2 km".
  final String approx;

  /// The map's place marker, for screen readers: "N grupper".
  final String groupsHere;

  /// Tooltip on the reorder handle.
  final String dragToMove;

  static const da = GroupsExploreAppMessages._(
    approx: 'ca.',
    groupsHere: 'Grupper her',
    dragToMove: 'Træk for at flytte',
  );

  static const en = GroupsExploreAppMessages._(
    approx: 'approx.',
    groupsHere: 'Groups here',
    dragToMove: 'Drag to move',
  );

  // Greenlandic not translated yet: Danish, as Theta does for pending texts
  // (upstream's APPROX also uses "ca." for kl).
  static const kl = da;

  static GroupsExploreAppMessages forLocale(AppLocale l) => switch (l) {
    AppLocale.da => da,
    AppLocale.en => en,
    AppLocale.kl => kl,
  };

  static GroupsExploreAppMessages of(BuildContext context) =>
      forLocale(appLocaleOf(context));
}

class GroupsCreateAppMessages {
  const GroupsCreateAppMessages._({
    required this.setPin,
    required this.moveOrRemovePin,
  });

  final String setPin;
  final String moveOrRemovePin;

  static const da = GroupsCreateAppMessages._(
    setPin: 'Sæt en nål på kortet',
    moveOrRemovePin: 'Flyt nålen',
  );

  static const en = GroupsCreateAppMessages._(
    setPin: 'Set a pin on the map',
    moveOrRemovePin: 'Move the pin',
  );

  // Greenlandic not translated yet: Danish, as Theta does for pending texts.
  static const kl = da;

  static GroupsCreateAppMessages forLocale(AppLocale l) => switch (l) {
    AppLocale.da => da,
    AppLocale.en => en,
    AppLocale.kl => kl,
  };

  static GroupsCreateAppMessages of(BuildContext context) =>
      forLocale(appLocaleOf(context));
}
