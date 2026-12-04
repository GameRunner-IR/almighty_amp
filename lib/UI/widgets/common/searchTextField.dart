import 'package:flutter/material.dart';

import '../../theme.dart';

class SearchTextField extends StatelessWidget {
  final TextEditingController controller;
  final void Function(String?)? onSearch;

  const SearchTextField({Key? key, required this.controller, this.onSearch})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onSubmitted: onSearch,
      decoration: InputDecoration(
        hintText: "Search",
        hintStyle: const TextStyle(color: AppColors.textMuted),
        prefixIcon: const Icon(
          Icons.search,
          color: AppColors.textMuted,
        ),
        suffixIcon: IconButton(
          onPressed: () {
            controller.clear();
            FocusScope.of(context).unfocus();
          },
          icon: const Icon(Icons.clear),
          color: AppColors.textMuted,
        ),
      ),
    );
  }
}
