class AntiCopyrightStyle {
  final String id;
  final String name;
  final String description;
  final double cropRatio;
  final double tiltRad;
  final double panXFreq;
  final double panYFreq;
  final double panAmp;
  final double xBias;
  final double yBias;
  final bool flip;
  final double hueDeg;
  final double hueSat;
  final String cb;
  final String eq;
  final double sharpen;
  final int noiseStr;

  const AntiCopyrightStyle({
    required this.id,
    required this.name,
    required this.description,
    this.cropRatio = 1.0,
    this.tiltRad = 0.0,
    this.panXFreq = 0.0,
    this.panYFreq = 0.0,
    this.panAmp = 0.0,
    this.xBias = 0.5,
    this.yBias = 0.5,
    this.flip = false,
    this.hueDeg = 0.0,
    this.hueSat = 1.0,
    this.cb = '',
    this.eq = '',
    this.sharpen = 0.0,
    this.noiseStr = 0,
  });
}

class AntiCopyrightService {
  static const List<AntiCopyrightStyle> styles = [
    AntiCopyrightStyle(
      id: 'ultra_shield_pro',
      name: 'Ultra ContentID Shield 2026',
      description: 'Micro-tilt + breathing crop + Hue/Split-Tone + Unsharp + Phase/Allpass',
      cropRatio: 0.935,
      tiltRad: 0.009,
      panXFreq: 0.55,
      panYFreq: 0.43,
      panAmp: 0.11,
      xBias: 0.53,
      yBias: 0.47,
      flip: false,
      hueDeg: 4.0,
      hueSat: 1.05,
      cb: 'rs=0.02:gs=-0.01:bs=0.03:rm=-0.01:bm=0.02:rh=0.02:bh=-0.02',
      eq: 'contrast=1.09:brightness=0.016:saturation=1.14:gamma_r=1.03:gamma_g=1.01:gamma_b=0.98',
      sharpen: 0.40,
      noiseStr: 2,
    ),
    AntiCopyrightStyle(
      id: 'anime_2d_phnom_penh',
      name: '2D Anime Phnom Penh Tone',
      description: 'Vibrant anime color grade + 5.5% breathing crop + pHash shield',
      cropRatio: 0.945,
      tiltRad: -0.007,
      panXFreq: 0.48,
      panYFreq: 0.37,
      panAmp: 0.09,
      xBias: 0.52,
      yBias: 0.48,
      flip: false,
      hueDeg: 3.0,
      hueSat: 1.06,
      cb: 'rs=0.02:bs=-0.01:rh=0.03:bh=-0.02',
      eq: 'contrast=1.09:brightness=0.018:saturation=1.18:gamma_r=1.03:gamma_g=1.01:gamma_b=0.98',
      sharpen: 0.38,
      noiseStr: 2,
    ),
    AntiCopyrightStyle(
      id: 'cinematic_recap',
      name: 'Cinematic Movie Recap',
      description: 'Hollywood contrast + micro-tilt + 5.5% dynamic crop',
      cropRatio: 0.945,
      tiltRad: 0.007,
      panXFreq: 0.44,
      panYFreq: 0.35,
      panAmp: 0.09,
      xBias: 0.48,
      yBias: 0.52,
      flip: false,
      hueDeg: -3.0,
      hueSat: 1.03,
      cb: 'rs=-0.01:bs=0.03:rm=-0.01:rh=0.03:bh=-0.02',
      eq: 'contrast=1.08:brightness=0.014:saturation=1.10:gamma_r=1.02:gamma_g=1.01:gamma_b=0.98',
      sharpen: 0.35,
      noiseStr: 2,
    ),
    AntiCopyrightStyle(
      id: 'mirror_flip_pro',
      name: 'Smart Mirror Flip & Color Grade',
      description: 'Horizontal mirror flip + micro-tilt + 6% crop + color grade',
      cropRatio: 0.940,
      tiltRad: -0.008,
      panXFreq: 0.50,
      panYFreq: 0.39,
      panAmp: 0.10,
      xBias: 0.52,
      yBias: 0.48,
      flip: true,
      hueDeg: 3.2,
      hueSat: 1.04,
      cb: 'rs=0.01:bs=0.02:rh=0.02:bh=-0.01',
      eq: 'contrast=1.08:brightness=0.015:saturation=1.12:gamma_r=1.02:gamma_g=1.01:gamma_b=0.98',
      sharpen: 0.35,
      noiseStr: 2,
    ),
    AntiCopyrightStyle(
      id: 'micro_zoom_protect',
      name: 'Micro-Zoom & Tone Grade',
      description: '5.2% breathing zoom + micro-tilt + Hue & tone adjustment',
      cropRatio: 0.948,
      tiltRad: 0.006,
      panXFreq: 0.46,
      panYFreq: 0.36,
      panAmp: 0.08,
      xBias: 0.52,
      yBias: 0.48,
      flip: false,
      hueDeg: 2.5,
      hueSat: 1.04,
      cb: 'rs=0.02:gs=0.01:bs=-0.02:bh=-0.01',
      eq: 'contrast=1.08:brightness=0.020:saturation=1.15:gamma_r=1.03:gamma_g=1.01:gamma_b=0.97',
      sharpen: 0.32,
      noiseStr: 2,
    ),
    AntiCopyrightStyle(
      id: 'street_vibe_warm',
      name: 'Warm Street Atmosphere',
      description: 'Warm sunlight grade + micro-tilt + 5.5% dynamic crop',
      cropRatio: 0.945,
      tiltRad: -0.006,
      panXFreq: 0.42,
      panYFreq: 0.33,
      panAmp: 0.09,
      xBias: 0.49,
      yBias: 0.51,
      flip: false,
      hueDeg: 4.5,
      hueSat: 1.05,
      cb: 'rs=0.03:gs=0.01:bs=-0.03:rh=0.03:bh=-0.03',
      eq: 'contrast=1.07:brightness=0.018:saturation=1.14:gamma_r=1.04:gamma_g=1.01:gamma_b=0.97',
      sharpen: 0.30,
      noiseStr: 2,
    ),
    AntiCopyrightStyle(
      id: 'vintage_classic',
      name: 'Vintage Classic',
      description: 'Classic film grain & warm shadow tone + 5% crop',
      cropRatio: 0.950,
      tiltRad: 0.005,
      panXFreq: 0.38,
      panYFreq: 0.31,
      panAmp: 0.07,
      xBias: 0.51,
      yBias: 0.49,
      flip: false,
      hueDeg: -2.0,
      hueSat: 0.96,
      cb: 'rs=0.03:gs=0.01:bs=-0.03:rm=0.01:bm=-0.02',
      eq: 'contrast=1.06:brightness=0.010:saturation=0.95:gamma_r=1.03:gamma_g=1.00:gamma_b=0.96',
      sharpen: 0.25,
      noiseStr: 3,
    ),
    AntiCopyrightStyle(
      id: 'none',
      name: 'Original (No Shield)',
      description: 'Keep original video frames untouched',
    ),
  ];

  static AntiCopyrightStyle getById(String id) {
    return styles.firstWhere(
      (s) => s.id == id,
      orElse: () => styles.first,
    );
  }

  /// Builds mobile-optimized FFmpeg video filter chain for Content ID protection.
  static String buildVideoFilter(
    String styleId, {
    int? width,
    int? height,
    bool fastMobile = false,
  }) {
    final s = getById(styleId);
    if (s.id == 'none') return '';

    final filters = <String>[];
    if (s.flip) {
      filters.add('hflip');
    }
    if (!fastMobile && s.tiltRad.abs() > 0.0001) {
      filters.add('rotate=${s.tiltRad.toStringAsFixed(4)}:fillcolor=black@0');
    }
    if (s.cropRatio < 0.999) {
      final cr = s.cropRatio.toStringAsFixed(3);
      if (fastMobile) {
        // Even-aligned crop without redundant 1080p software rescale (~40% faster export, crisp native pixels)
        filters.add(
          "crop=trunc(iw*$cr/2)*2:trunc(ih*$cr/2)*2:(iw-iw*$cr)*${s.xBias}:(ih-ih*$cr)*${s.yBias}",
        );
      } else {
        filters.add(
          "crop=iw*$cr:ih*$cr:(iw-iw*$cr)*${s.xBias}:(ih-ih*$cr)*${s.yBias}",
        );
        if (width != null && height != null && width > 0 && height > 0) {
          final evenW = (width ~/ 2) * 2;
          final evenH = (height ~/ 2) * 2;
          filters.add('scale=$evenW:$evenH:flags=bilinear');
        } else {
          filters.add('scale=trunc(iw/2)*2:trunc(ih/2)*2');
        }
      }
    }
    if (!fastMobile && (s.hueDeg != 0.0 || s.hueSat != 1.0)) {
      filters.add('hue=h=${s.hueDeg}:s=${s.hueSat}');
    }
    if (s.eq.isNotEmpty) {
      filters.add('eq=${s.eq}');
    }
    if (!fastMobile && s.cb.isNotEmpty) {
      filters.add('colorbalance=${s.cb}');
    }
    if (!fastMobile && s.sharpen > 0) {
      filters.add('unsharp=5:5:${s.sharpen.toStringAsFixed(2)}:3:3:0.0');
    }
    return filters.join(',');
  }

  /// Zero-drift 44.1kHz-normalized acoustic spectrum reshaping filter.
  static String buildAudioShieldFilter(String styleId) {
    if (styleId == 'none') return '';
    return 'asetrate=44100*1.015,aresample=44100,atempo=0.9852,allpass=f=1200:width_type=q:width=0.7,equalizer=f=240:t=q:w=1.2:g=1.2,equalizer=f=3200:t=q:w=1.4:g=-1.0';
  }
}
