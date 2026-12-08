import 'package:flutter/material.dart';
import 'package:pak_geodata/pak_geodata.dart' as pk;

import '../core/i18n.dart';
import '../data/models.dart';

Future<City?> pickPakistanCity(BuildContext context, List<City> cities) =>
    showSearch<City?>(context: context, delegate: _CitySearch(cities));

Future<Area?> pickPakistanArea(BuildContext context, List<Area> areas) =>
    showSearch<Area?>(context: context, delegate: _AreaSearch(areas));

class _CitySearch extends SearchDelegate<City?> {
  _CitySearch(this.cities);
  final List<City> cities;
  String _district(String name) => pk.getAllCities().where((c) => c.name.toLowerCase() == name.toLowerCase())
      .map((c) => c.district).firstOrNull ?? '';

  @override
  String get searchFieldLabel => bi(('Search city or district', 'شہر یا ضلع تلاش کریں'));
  @override
  List<Widget>? buildActions(BuildContext context) => [IconButton(icon: const Icon(Icons.clear), onPressed: () => query = '')];
  @override
  Widget? buildLeading(BuildContext context) => BackButton(onPressed: () => close(context, null));
  @override
  Widget buildResults(BuildContext context) => _results(context);
  @override
  Widget buildSuggestions(BuildContext context) => _results(context);

  Widget _results(BuildContext context) {
    final q = query.trim().toLowerCase();
    final matches = cities.where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || _district(c.name).toLowerCase().contains(q)).take(80);
    return ListView(children: [for (final city in matches)
      ListTile(leading: const Icon(Icons.location_city), title: Text(city.name),
        subtitle: Text(_district(city.name).isEmpty ? bi(('City / district', 'شہر / ضلع')) : '${bi(('District', 'ضلع'))}: ${_district(city.name)}'),
        onTap: () => close(context, city))]);
  }
}

class _AreaSearch extends SearchDelegate<Area?> {
  _AreaSearch(this.areas);
  final List<Area> areas;
  @override
  String get searchFieldLabel => bi(('Search area, sector or neighbourhood', 'علاقہ، سیکٹر یا محلہ تلاش کریں'));
  @override
  List<Widget>? buildActions(BuildContext context) => [IconButton(icon: const Icon(Icons.clear), onPressed: () => query = '')];
  @override
  Widget? buildLeading(BuildContext context) => BackButton(onPressed: () => close(context, null));
  @override
  Widget buildResults(BuildContext context) => _results(context);
  @override
  Widget buildSuggestions(BuildContext context) => _results(context);
  Widget _results(BuildContext context) {
    final q = query.trim().toLowerCase();
    final matches = areas.where((a) => q.isEmpty || a.name.toLowerCase().contains(q)).take(100);
    return ListView(children: [for (final area in matches)
      ListTile(leading: const Icon(Icons.place_outlined), title: Text(area.name), onTap: () => close(context, area))]);
  }
}
