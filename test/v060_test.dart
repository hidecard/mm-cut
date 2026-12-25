import 'package:flutter_test/flutter_test.dart';
import 'package:mm_cut/core/auto_caption.dart';
import 'package:mm_cut/core/core_service.dart';
import 'package:mm_cut/core/models.dart';
import 'package:mm_cut/core/project_file.dart';

Clip clip({
  ChromaKeyPreset chroma = ChromaKeyPreset.none,
  MaskShape mask = MaskShape.none,
  List<Keyframe>? kf,
}) => Clip(
  id: 'c1',
  name: 'a.mp4',
  sourcePath: '/tmp/a.mp4',
  sourceDuration: 10,
  chromaKey: chroma,
  maskShape: mask,
  keyframes: kf,
);

void main() {
  test('easing curves', () {
    expect(KeyframeEasing.linear.apply(0.5), 0.5);
    expect(KeyframeEasing.easeIn.apply(0.5), 0.25);
    expect(KeyframeEasing.easeOut.apply(0.5), 0.75);
    expect(KeyframeEasing.smooth.apply(0.5), 0.5);
    final ks = [
      Keyframe(time: 0, scale: 1, easing: KeyframeEasing.easeIn),
      Keyframe(time: 2, scale: 2),
    ];
    expect(keyframeAt(ks, 1).scale, closeTo(1.25, 1e-9));
  });
  test('export chroma + mask + eased keyframes', () {
    const core = LocalCoreService();
    final plan = core.exportPlan(
      [
        clip(
          chroma: ChromaKeyPreset.green,
          mask: MaskShape.circle,
          kf: [
            Keyframe(time: 0, scale: 1, easing: KeyframeEasing.easeOut),
            Keyframe(time: 2, scale: 1.5),
          ],
        ),
      ],
      const ExportSettings(),
      'out.mp4',
    );
    final joined = plan.join(' ');
    expect(joined, contains('chromakey=0x00FF00'));
    expect(joined, contains('despill=type=green'));
    expect(joined, contains('geq='));
    expect(joined, contains('1-(1-'));
  });
  test('caption cleanup Burmese', () {
    expect(
      cleanCaptionText('မင်္ဂလာပါ ။နေကောင်းလား ၊'),
      'မင်္ဂလာပါ။ နေကောင်းလား၊',
    );
    expect(cleanCaptionText('hello  world .'), 'hello world.');
    final long = cleanCaptionText(
      'ဒီနေ့ ရာသီဥတု ကောင်းပါတယ်၊ အားလုံး အပြင်ထွက် လမ်းလျှောက်ကြမယ်၊ ပျော်စရာကောင်းမယ်',
    );
    expect(long, contains('\n'));
  });
  test('project roundtrip chroma/mask/easing', () {
    final proj = MmCutProject(
      clips: [
        clip(
          chroma: ChromaKeyPreset.blue,
          mask: MaskShape.rounded,
          kf: [Keyframe(time: 0, easing: KeyframeEasing.smooth)],
        ),
      ],
      cues: const [],
    );
    final back = MmCutProject.decode(proj.encode());
    expect(back.clips.single.chromaKey, ChromaKeyPreset.blue);
    expect(back.clips.single.maskShape, MaskShape.rounded);
    expect(back.clips.single.keyframes.single.easing, KeyframeEasing.smooth);
  });
}
