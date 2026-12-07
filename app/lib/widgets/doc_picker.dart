import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/i18n.dart';

class PickedDoc {
  PickedDoc(this.bytes, this.ext, this.name);
  final Uint8List bytes;
  final String ext;
  final String name;
}

/// Picks an image (or PDF) and keeps the bytes in memory until upload.
class DocPickerTile extends StatelessWidget {
  const DocPickerTile({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.allowPdf = true,
    this.required = true,
  });
  final Bi label;
  final PickedDoc? value;
  final ValueChanged<PickedDoc?> onChanged;
  final bool allowPdf;
  final bool required;

  Future<void> _pick(BuildContext context) async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', if (allowPdf) 'pdf'],
    );
    if (f == null) return;
    final size = f.lengthSync() ?? await f.length() ?? 0;
    if (size > 5 * 1024 * 1024) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bi(('File must be under 5 MB', 'فائل 5MB سے کم ہو')))));
      }
      return;
    }
    final bytes = await f.readAsBytes();
    onChanged(PickedDoc(bytes, (f.extension ?? 'jpg').toLowerCase(), f.name));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final has = value != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: has ? scheme.primary : scheme.outlineVariant),
        ),
        tileColor: Colors.white,
        leading: has && value!.ext != 'pdf'
            ? ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.memory(value!.bytes, width: 44, height: 44, fit: BoxFit.cover),
              )
            : Icon(has ? Icons.picture_as_pdf : Icons.upload_file, color: scheme.primary),
        title: Text('${bi(label)}${required ? ' *' : ''}'),
        subtitle: Text(has ? value!.name : 'Tap to upload (JPG/PNG${allowPdf ? '/PDF' : ''}, max 5 MB)',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: has ? IconButton(icon: const Icon(Icons.close), onPressed: () => onChanged(null)) : null,
        onTap: () => _pick(context),
      ),
    );
  }
}
