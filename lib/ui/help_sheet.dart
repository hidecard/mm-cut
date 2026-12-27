/// Burmese-first help sheet: 5 CapCut-easy steps, shown on first
/// launch and from the help button.
library;

import 'package:flutter/material.dart';

import 'design_system.dart';

const helpSteps = <(IconData, String, String)>[
  (
    Icons.add_circle_outline,
    '၁။ Project အသစ်ဖွင့်ပါ',
    'Home မှာ New project နှိပ်ပါ၊ ဒါမှမဟုတ် Template တစ်ခုရွေးပါ။',
  ),
  (
    Icons.video_library_outlined,
    '၂။ Video / ဓာတ်ပုံ ထည့်ပါ',
    'Timeline မှာ Add clip နှိပ်ပြီး ဖုန်းထဲက video ရွေးပါ။ '
        'Trim, split, စာသား, sticker, music အကုန် ထည့်လို့ရပါတယ်။',
  ),
  (
    Icons.auto_awesome_outlined,
    '၃။ AI သုံးပါ (အခမဲ့၊ offline)',
    'AI pack တစ်ခါ install လုပ်ထားပါ — Auto Cap (မြန်မာ '
        'caption), AI Remove (နောက်ခံ ဖျောက်), AI Voice '
        '(မြန်မာ အသံ) အင်တာနက်မလိုဘဲ သုံးလို့ရပါတယ်။',
  ),
  (
    Icons.ios_share_outlined,
    '၄။ Export ထုတ်ပါ',
    'TikTok / YouTube preset ရွေးပြီး Export နှိပ်ပါ။ '
        'Watermark မပါပါ။ ပြီးရင် Gallery ထဲ auto သိမ်းပြီး '
        'Share တန်းလုပ်လို့ရပါတယ်။',
  ),
  (
    Icons.health_and_safety_outlined,
    '၅။ အလုပ်မလုပ်ရင်',
    'Home မှာ Diagnostics (စစ်ဆေးရန်) ဖွင့်ပြီး Copy report '
        'နှိပ်ကာ report ပို့ပေးပါ — ဘာပျက်နေလဲ တန်းသိရပါတယ်။',
  ),
];

Future<void> showHelpSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.88,
            maxWidth: 640,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(
              MmSpace.xl,
              MmSpace.xs,
              MmSpace.xl,
              MmSpace.xl,
            ),
            children: [
              Text(
                'Mm Cut သုံးနည်း · How to use',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'အခမဲ့ · Watermark မရှိ · AI က ဖုန်းထဲမှာပဲ အလုပ်လုပ်',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: MmSpace.lg),
              for (final (icon, title, body) in helpSteps) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.primaryContainer,
                      child: Icon(
                        icon,
                        size: 20,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: MmSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(body),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpace.lg),
              ],
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text(
                  'စတင်မယ် · Start editing',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
