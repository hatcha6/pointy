/// The Linux runner publishes how it chose to draw; these are the rows that
/// say so in a field export.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:pointy_frontend/src/core/analytics_host_facts_io.dart';

void main() {
  test('an old GPU drawn in software is described in full', () {
    final facts = linuxRendererFacts({
      'POINTY_RENDERER': 'software',
      'POINTY_RENDERER_REASON': 'old_gpu',
      'POINTY_GL_VERSION': '2.1',
      'POINTY_GL_RENDERER': 'Mesa Intel(R) HD Graphics (ILK)',
      'POINTY_GL_VENDOR': 'Intel',
      'HOME': '/home/till',
    });

    expect(facts, {
      'renderer': 'software',
      'renderer_reason': 'old_gpu',
      'gl_version': '2.1',
      'gl_renderer': 'Mesa Intel(R) HD Graphics (ILK)',
      'gl_vendor': 'Intel',
    });
  });

  test('a runner that predates the probe records nothing', () {
    expect(linuxRendererFacts({'HOME': '/home/till'}), isEmpty);
  });

  test('blank values are left out and long ones are cut', () {
    final facts = linuxRendererFacts({
      'POINTY_RENDERER': 'impeller',
      'POINTY_GL_VENDOR': '  ',
      'POINTY_GL_RENDERER': 'x' * 300,
    });

    expect(facts.keys, unorderedEquals(['renderer', 'gl_renderer']));
    expect((facts['gl_renderer']! as String).length, 120);
  });
}
