/// Builds copy-ready AI image generation prompts (Gemini / ChatGPT) tailored
/// to each KALLAH POS entity type (product, category, customer, supplier,
/// asset, expense, staff, branch) and 1:1 square POS thumbnail framing.
abstract final class EntityImagePromptBuilder {
  static const List<String> supportedLanguages = <String>[
    'English',
    'Tamil',
    'Malayalam',
    'Hindi',
  ];

  static const List<String> quickRibbonTags = <String>[
    'PARCEL',
    'SPECIAL',
    'HOT',
    'COMBO',
    'NEW',
  ];

  static bool supportsRelatedIngredients(String entityKind) {
    final kind = entityKind.trim().toLowerCase();
    return kind == 'product' || kind == 'category';
  }

  static String kindLabel(String entityKind) => switch (entityKind.trim().toLowerCase()) {
    'product' => 'Product',
    'category' => 'Category',
    'unit' => 'Unit of Measure',
    'customer' => 'Customer',
    'supplier' => 'Supplier',
    'asset' => 'Asset / Equipment',
    'expense' => 'Expense',
    'staff' || 'employee' => 'Staff Member',
    'branch' => 'Branch / Store',
    _ => 'Item',
  };

  static String _photographyRole(String entityKind) =>
      switch (entityKind.trim().toLowerCase()) {
        'product' =>
          'real, ultra-high-resolution 1:1 square commercial DSLR food/retail product photograph of the exact product listed above, designed for a POS billing screen thumbnail',
        'category' =>
          'real, ultra-high-resolution 1:1 square commercial studio tabletop photograph representing a neat, appetizing assortment for the product category listed above, designed for a POS category tile',
        'unit' =>
          'real, crisp, ultra-high-resolution 1:1 square commercial studio photograph clearly representing the retail measurement/packaging unit listed above (for example: neat kraft box for Box, brass/digital weighing scale weights for Kilogram/Gram, glass measuring jug for Liter/Milliliter, single neat retail pack for Piece/Pack), designed for a POS unit tile',
        'customer' =>
          'real, crisp, natural 1:1 square studio portrait/profile photograph suitable for a POS customer profile avatar',
        'supplier' =>
          'real, clean, ultra-high-resolution 1:1 square commercial photography of representative wholesale supply goods/packaging representing the supplier listed above, suitable for a POS supplier card',
        'asset' =>
          'real, crisp, ultra-high-resolution 1:1 square commercial product photograph of the exact shop equipment/asset listed above, designed for a POS asset register thumbnail',
        'expense' =>
          'real, clean, ultra-high-resolution 1:1 square commercial still-life photograph clearly representing the business expense category listed above, designed for a POS expense icon tile',
        'branch' =>
          'real, clean, ultra-high-resolution 1:1 square architectural photograph of a modern Indian retail shopfront/counter matching the branch listed above',
        _ =>
          'real, ultra-high-resolution 1:1 square commercial DSLR photograph of the exact subject listed above, designed for a POS thumbnail',
      };

  static String _backgroundSetting(String entityKind) =>
      switch (entityKind.trim().toLowerCase()) {
        'product' || 'category' =>
          'a natural, realistic setting suited to the item (e.g., warm Indian cafe/juice bar/bakery wooden counter or clean retail shelf)',
        'unit' =>
          'a clean, brightly lit modern retail shop counter or neat commercial packaging/weighing tabletop',
        'customer' =>
          'a clean, soft-lit neutral modern studio or warm cafe environment',
        'supplier' =>
          'a tidy commercial warehouse/wholesale store counter environment',
        'asset' =>
          'a clean modern retail shop counter or commercial kitchen/workspace environment',
        'expense' =>
          'a clean, tidy modern retail office desk or shop environment',
        _ => 'a natural, context-matching real-world retail setting',
      };

  /// Generates the full copy-ready prompt from the selected parameters.
  static String build({
    required String entityKind,
    required String subjectName,
    required bool blurredBackground,
    bool relatedIngredients = true,
    String text1 = '',
    String text1Language = 'English',
    String text2 = '',
  }) {
    final kind = entityKind.trim().toLowerCase();
    final subject = subjectName.trim();
    final cleanText1 = text1.trim();
    final cleanText2 = text2.trim();
    final cleanLang = text1Language.trim().isEmpty
        ? 'English'
        : text1Language.trim();
    final showIngredients = supportsRelatedIngredients(kind);

    final buf = StringBuffer()
      ..writeln('${kindLabel(kind)}: $subject')
      ..writeln('Background: ${blurredBackground ? 'YES' : 'NO'}');
    if (showIngredients) {
      buf.writeln('Related Ingredients: ${relatedIngredients ? 'AUTO' : 'NO'}');
    }
    buf.writeln(
      'Text 1 (Bottom-Right Overlay): ${cleanText1.isEmpty ? 'NONE' : cleanText1}',
    );
    if (cleanText1.isNotEmpty) {
      buf.writeln('Text 1 Language: $cleanLang');
    }
    buf
      ..writeln(
        'Text 2 (Top-Right Ribbon): ${cleanText2.isEmpty ? 'NONE' : cleanText2}',
      )
      ..writeln()
      ..writeln('Create a ${_photographyRole(kind)}.')
      ..writeln()
      ..writeln('Strict Photography & Realism Rules:')
      ..writeln(
        '- Style: 100% authentic commercial DSLR photography (shot on 85mm f/2.8 lens). Strictly NO cartoon, NO animation, NO 3D CGI render, NO vector illustration, NO artificial glossy plastic look.',
      )
      ..writeln(
        '- Quality: Razor-sharp focus on the main subject, natural realistic textures, authentic lighting, and true-to-life colors.',
      );

    if (showIngredients) {
      if (relatedIngredients) {
        buf.writeln(
          '- Related Ingredients: For juices, milkshakes, teas, or flavored items, place fresh, crisp matching real ingredients naturally right beside the base (e.g., fresh cut watermelon slices for Watermelon Juice, lemon halves & mint leaves for Lemon Tea, ginger/cardamom for Masala Tea) so the item is instantly recognizable even at small thumbnail size. Keep it neat and uncluttered.',
        );
      } else {
        buf.writeln(
          '- Related Ingredients: Show ONLY the single hero item with zero extra side props or garnishes.',
        );
      }
    }

    buf
      ..writeln(
        '- POS Square Framing: 1:1 square aspect ratio. Center the hero subject cleanly with ~18% breathing margin around all four sides so center-cropping into small POS square/rounded tiles (160px / 256px) never cuts off the subject. No human hands, no watermarks, no random brand logos, no price tags.',
      )
      ..writeln()
      ..writeln('Background Rule:');

    if (blurredBackground) {
      buf.writeln(
        '- Place the subject in ${_backgroundSetting(kind)} with heavy, creamy shallow-depth-of-field bokeh blur so the centered subject pops out sharply at small thumbnail sizes.',
      );
    } else {
      buf
        ..writeln('- Isolate ONLY the subject cleanly with zero backdrop or table.')
        ..writeln(
          '- Output a true 100% transparent alpha-channel PNG background (NO fake grey/white checkerboard pattern).',
        )
        ..writeln(
          '- If the image generator does not support true alpha transparency, render on a completely flat, pure uniform #FFFFFF solid white seamless background with razor-sharp edges and NO grey vignette or outer shadow so it blends seamlessly on POS cards and cuts out cleanly in 1 click.',
        );
    }

    buf
      ..writeln()
      ..writeln('Text Overlay Rules (FOLLOW STRICTLY):');

    if (cleanText1.isEmpty && cleanText2.isEmpty) {
      buf.writeln(
        '- Do NOT add ANY text, bottom bar, corner ribbon, badge, label, or graphics anywhere on the image. Pure clean photograph only.',
      );
    } else {
      if (cleanText1.isEmpty) {
        buf.writeln(
          '- Text 1 (Bottom-Right Overlay): NONE. Do NOT add any bottom overlay bar or bottom text.',
        );
      } else {
        buf.writeln(
          '- Text 1 (Bottom-Right Overlay): Shift the main subject slightly upward so nothing important is covered. Add a sleek, subtle dark translucent gradient strip along the bottom edge (bottom 18% of the square) with clean, bold, RIGHT-ALIGNED white typography placed strictly in the bottom-right corner reading "$cleanText1" in $cleanLang script. Leave the bottom-left 38% completely clear and empty for the POS price badge so the price and product name never overlap. Ensure crisp, properly formed characters legible at thumbnail size.',
        );
      }
      if (cleanText2.isEmpty) {
        buf.writeln(
          '- Text 2 (Top-Right Ribbon): NONE. Do NOT add any corner ribbon, tag, or badge.',
        );
      } else {
        buf.writeln(
          '- Text 2 (Top-Right Corner Cross Ribbon): Add a crisp 45-degree diagonal corner ribbon banner across the top-right corner (tucked safely inside the 1:1 square margin so rounded thumbnail corners do not clip it) in high-contrast deep red/orange with bold white uppercase text reading "$cleanText2".',
        );
      }
    }

    return buf.toString().trimRight();
  }
}
