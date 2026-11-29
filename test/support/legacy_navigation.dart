import 'package:manxia/data/library.dart';

Library withLegacyNavigation(Library library) {
  library.options.putIfAbsent('navigation', () => [0, 1, 4, 3]);
  return library;
}
