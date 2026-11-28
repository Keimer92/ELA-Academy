import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

class Country {
  final String iso;
  final String name;
  final String dial;

  const Country({required this.iso, required this.name, required this.dial});

  String get flagAsset => 'assets/flags/$iso.svg';
}

const List<Country> kCountries = [
  Country(iso: 'ni', name: 'Nicaragua', dial: '+505'),
  Country(iso: 'cr', name: 'Costa Rica', dial: '+506'),
  Country(iso: 'hn', name: 'Honduras', dial: '+504'),
  Country(iso: 'sv', name: 'El Salvador', dial: '+503'),
  Country(iso: 'gt', name: 'Guatemala', dial: '+502'),
  Country(iso: 'pa', name: 'Panamá', dial: '+507'),
  Country(iso: 'mx', name: 'México', dial: '+52'),
  Country(iso: 'us', name: 'Estados Unidos', dial: '+1'),
  Country(iso: 'ca', name: 'Canadá', dial: '+1'),
  Country(iso: 'es', name: 'España', dial: '+34'),
  Country(iso: 'co', name: 'Colombia', dial: '+57'),
  Country(iso: 've', name: 'Venezuela', dial: '+58'),
  Country(iso: 'ec', name: 'Ecuador', dial: '+593'),
  Country(iso: 'pe', name: 'Perú', dial: '+51'),
  Country(iso: 'bo', name: 'Bolivia', dial: '+591'),
  Country(iso: 'cl', name: 'Chile', dial: '+56'),
  Country(iso: 'ar', name: 'Argentina', dial: '+54'),
  Country(iso: 'uy', name: 'Uruguay', dial: '+598'),
  Country(iso: 'py', name: 'Paraguay', dial: '+595'),
  Country(iso: 'br', name: 'Brasil', dial: '+55'),
  Country(iso: 'do', name: 'República Dominicana', dial: '+1'),
  Country(iso: 'pr', name: 'Puerto Rico', dial: '+1'),
];

final Country kDefaultCountry = kCountries.first;

/// Devuelve el país cuyo código de marcado coincide con el inicio del teléfono.
Country countryFromPhone(String? phone) {
  final value = (phone ?? '').trim();
  if (value.isEmpty || !value.startsWith('+')) return kDefaultCountry;
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  Country best = kDefaultCountry;
  var bestLen = 0;
  for (final c in kCountries) {
    final d = c.dial.replaceAll('+', '');
    if (digits.startsWith(d) && d.length > bestLen) {
      best = c;
      bestLen = d.length;
    }
  }
  return best;
}

/// Parte local del teléfono (sin el código de marcado del país).
String phoneLocalPart(String? phone) {
  final value = (phone ?? '').trim();
  if (value.isEmpty) return '';
  final country = countryFromPhone(value);
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  final dial = country.dial.replaceAll('+', '');
  if (value.startsWith('+') && digits.startsWith(dial)) {
    return digits.substring(dial.length);
  }
  return digits;
}

/// Compone el teléfono listo para WhatsApp: código de marcado + número.
String composePhone(Country country, String local) {
  final digits = local.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';
  return '${country.dial}$digits';
}

class CountryFlag extends StatelessWidget {
  final Country country;
  final double width;
  final double height;

  const CountryFlag({
    super.key,
    required this.country,
    this.width = 24,
    this.height = 17,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: Colors.black.withAlpha(30), width: 0.7),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2.3),
        child: SvgPicture.asset(
          country.flagAsset,
          width: width,
          height: height,
          fit: BoxFit.cover,
        ),
      ),
    );
  }
}

/// Campo de teléfono con selector de país (bandera + código de marcado).
class CountryPhoneField extends StatelessWidget {
  final TextEditingController controller;
  final Country country;
  final ValueChanged<Country> onCountryChanged;
  final String label;
  final String? hint;
  final String? Function(String?)? validator;
  final bool autofocus;

  const CountryPhoneField({
    super.key,
    required this.controller,
    required this.country,
    required this.onCountryChanged,
    this.label = 'Teléfono',
    this.hint,
    this.validator,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.phone,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ()-]'))],
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: InkWell(
          onTap: () async {
            final picked = await showCountryPicker(context, current: country);
            if (picked != null) onCountryChanged(picked);
          },
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CountryFlag(country: country),
                const SizedBox(width: 6),
                Text(
                  country.dial,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                Icon(Icons.arrow_drop_down, size: 18, color: theme.colorScheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      ),
    );
  }
}

Future<Country?> showCountryPicker(BuildContext context, {required Country current}) async {
  return showDialog<Country>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        title: const Text('País', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 340,
          height: 420,
          child: ListView.builder(
            itemCount: kCountries.length,
            itemBuilder: (_, i) {
              final c = kCountries[i];
              final selected = c.iso == current.iso && c.dial == current.dial;
              return ListTile(
                dense: true,
                selected: selected,
                selectedTileColor: theme.colorScheme.primary.withAlpha(20),
                leading: CountryFlag(country: c),
                title: Text(c.name, style: const TextStyle(fontSize: 13.5)),
                trailing: Text(
                  c.dial,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                onTap: () => Navigator.of(ctx).pop(c),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
        ],
      );
    },
  );
}
