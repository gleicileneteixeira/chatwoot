import { LocalStorage } from 'shared/helpers/localStorage';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';

// The 'viper' key is the legacy saved-preference name for what is now
// the ATTO CRM mode; keeping the key means nobody's saved theme breaks.
export const ATTO_DARK_BACKGROUND = '#0B1220';
// Installer glow identity (owner-approved 2026-12-18): blue melts
// into violet instead of painting every accent flat blue.
export const ATTO_BLUE = '#3B82F6';
export const ATTO_VIOLET = '#8B5CF6';
// Legacy identity, kept commented for future reference (owner request
// 2026-12-16: do not delete, do not restore without her say-so):
//   ViperChat preset was { light: '#6F3935', dark: '#6F3935' } (brown)
//   with stock logos logo.svg / logo_dark.svg / logo_thumbnail.svg.
//   Chatwoot preset below ({ light: '#1F6FEB', dark: '#2F6FCE' },
//   light blue) only serves brand-new installs and saved prefs; on
//   the ATTO installation it is retired to the ATTO mode (see
//   normalizeThemeSettings). Current identity: ATTO CRM, navy
//   #0B1220 with the installer blue #3B82F6 -> violet #8B5CF6 glow;
//   text uses darker/lighter palette steps, so writing stays readable
//   in both themes.
export const BRAND_THEME_PRESETS = Object.freeze({
  viper: { light: ATTO_BLUE, dark: ATTO_BLUE },
  chatwoot: { light: '#1F6FEB', dark: '#2F6FCE' },
  glow: { light: '#7C3AED', dark: '#6D28D9' },
});

// A mode is a color + logo package. ATTO CRM carries its embedded logo
// (no manual upload needed); Glow and Custom keep the installation
// logo. An owner upload in the white-label fields always wins.
export const BRAND_THEME_LOGOS = Object.freeze({
  viper: {
    logo: '/brand-assets/logo_atto.svg',
    logoDark: '/brand-assets/logo_dark_atto.svg',
    logoThumbnail: '/brand-assets/logo_thumbnail_atto.svg',
  },
  chatwoot: {
    logo: '/brand-assets/logo_chatwoot.svg',
    logoDark: '/brand-assets/logo_dark_chatwoot.svg',
    logoThumbnail: '/brand-assets/logo_thumbnail_chatwoot.svg',
  },
});

const installationConfig = () =>
  typeof window !== 'undefined' ? window.globalConfig || {} : {};

// Default mode for a user who never saved a preference: the installation
// decides. ATTO CRM installations (including the legacy ViperChat name)
// stay on the ATTO mode; a configured BRAND_COLOR that matches no preset
// becomes the custom color; anything else is Chatwoot.
export const getDefaultThemeSettings = () => {
  const { INSTALLATION_NAME: name, BRAND_COLOR: brandColor } =
    installationConfig();
  const configured =
    typeof brandColor === 'string' && /^#[0-9a-f]{6}$/i.test(brandColor.trim())
      ? brandColor.trim().toUpperCase()
      : null;
  // The old Viper brown and the Chatwoot light blue saved as
  // BRAND_COLOR are retired with the old identity: neither must
  // resurrect as a custom color on the ATTO installation.
  const effectiveConfigured =
    configured === '#6F3935' ||
    (configured === '#1F6FEB' && ['ViperChat', 'ATTO CRM'].includes(name))
      ? null
      : configured;
  const preset = Object.entries(BRAND_THEME_PRESETS).find(
    ([, colors]) => colors.light === effectiveConfigured
  )?.[0];
  const brandTheme =
    preset ||
    (effectiveConfigured
      ? 'custom'
      : ['ViperChat', 'ATTO CRM'].includes(name)
        ? 'viper'
        : 'chatwoot');
  const customColor =
    effectiveConfigured ||
    BRAND_THEME_PRESETS[brandTheme]?.light ||
    '#1F6FEB';

  return Object.freeze({
    appearance_mode: 'auto',
    brand_theme: brandTheme,
    custom_brand_color: customColor,
    custom_brand_color_dark:
      BRAND_THEME_PRESETS[brandTheme]?.dark || customColor,
    custom_brand_color_dark_enabled: false,
    brand_intensity: 'balanced',
    // Bubble colors: official channel color by default (WhatsApp green,
    // Telegram blue...); 'system' follows the chosen system color.
    bubble_color_mode: 'channel',
    recent_brand_colors: [],
  });
};

export const DEFAULT_THEME_SETTINGS = getDefaultThemeSettings();

const APPEARANCE_MODES = new Set(['auto', 'light', 'dark']);
const BRAND_THEMES = new Set(['viper', 'chatwoot', 'glow', 'custom']);
// Saved preferences from before the rename used 'original' for Chatwoot.
const LEGACY_BRAND_THEMES = { original: 'chatwoot' };
const BRAND_INTENSITIES = new Set(['soft', 'balanced', 'vibrant']);
const BUBBLE_COLOR_MODES = new Set(['channel', 'system']);
const WOOT_STEPS = [25, 50, 75, 100, 200, 300, 400, 500, 600, 700, 800, 900];
// Neutral surfaces (sidebar/footer background, panels, borders, text)
// are fixed navy blue in the stylesheet. A chosen theme color must
// repaint them too, or the footer stays blue under a green theme.
const NEUTRAL_SURFACE_VARIABLES = [
  ...Array.from({ length: 12 }, (_, index) => `--slate-${index + 1}`),
  ...Array.from({ length: 12 }, (_, index) => `--gray-${index + 1}`),
  '--background-color',
  '--surface-1',
  '--surface-2',
  '--surface-active',
  '--background-input-box',
  '--border-container',
  '--border-strong',
  '--border-weak',
  '--solid-1',
  '--solid-2',
  '--solid-3',
  '--solid-active',
  '--card-color',
  '--button-color',
  '--label-background',
  '--alpha-1',
  '--alpha-2',
  '--alpha-3',
  '--overlay',
];
const THEME_COLOR_VARIABLES = [
  ...NEUTRAL_SURFACE_VARIABLES,
  '--brand-color',
  '--text-blue',
  '--text-purple',
  '--border-blue',
  '--solid-blue',
  '--solid-iris',
  '--solid-purple',
  '--brand-gradient-start',
  '--brand-gradient-end',
  ...Array.from({ length: 12 }, (_, index) => `--blue-${index + 1}`),
  ...Array.from({ length: 12 }, (_, index) => `--iris-${index + 1}`),
  ...Array.from({ length: 12 }, (_, index) => `--violet-${index + 1}`),
  ...WOOT_STEPS.map(step => `--woot-${step}`),
];

const clamp = value => Math.min(255, Math.max(0, Math.round(value)));

export const normalizeHexColor = color => {
  if (typeof color !== 'string') return null;
  const value = color.trim();
  if (/^#[0-9a-f]{6}$/i.test(value)) return value.toUpperCase();
  if (/^#[0-9a-f]{3}$/i.test(value)) {
    const [r, g, b] = value.slice(1).split('');
    return `#${r}${r}${g}${g}${b}${b}`.toUpperCase();
  }
  return null;
};

const hexToRgb = color => {
  const normalized =
    normalizeHexColor(color) || DEFAULT_THEME_SETTINGS.custom_brand_color;
  return {
    r: parseInt(normalized.slice(1, 3), 16),
    g: parseInt(normalized.slice(3, 5), 16),
    b: parseInt(normalized.slice(5, 7), 16),
  };
};

const rgbToHex = ({ r, g, b }) =>
  `#${[r, g, b]
    .map(channel => clamp(channel).toString(16).padStart(2, '0'))
    .join('')}`.toUpperCase();

const mix = (source, target, amount) => ({
  r: source.r + (target.r - source.r) * amount,
  g: source.g + (target.g - source.g) * amount,
  b: source.b + (target.b - source.b) * amount,
});

const adjustSaturation = (rgb, multiplier) => {
  const average = (rgb.r + rgb.g + rgb.b) / 3;
  return {
    r: average + (rgb.r - average) * multiplier,
    g: average + (rgb.g - average) * multiplier,
    b: average + (rgb.b - average) * multiplier,
  };
};

const rgbValue = rgb => `${clamp(rgb.r)} ${clamp(rgb.g)} ${clamp(rgb.b)}`;

const intensityMultiplier = intensity => {
  if (intensity === 'soft') return 0.72;
  if (intensity === 'vibrant') return 1.28;
  return 1;
};

const createPalette = (
  color,
  isDark,
  intensity,
  enhanceDarkSurfaces = false,
  darkSurfaceColor = null
) => {
  const base = adjustSaturation(
    hexToRgb(color),
    intensityMultiplier(intensity)
  );
  const white = { r: 255, g: 255, b: 255 };
  const black = { r: 0, g: 0, b: 0 };

  if (isDark) {
    const darkSurface = darkSurfaceColor
      ? hexToRgb(darkSurfaceColor)
      : enhanceDarkSurfaces
        ? { r: 18, g: 18, b: 20 }
        : black;
    const darkMixAmounts = enhanceDarkSurfaces
      ? [0.9, 0.78, 0.64, 0.52, 0.42, 0.32, 0.22, 0.12]
      : [0.91, 0.84, 0.76, 0.67, 0.58, 0.48, 0.37, 0.24];

    return [
      ...darkMixAmounts.map(amount => mix(base, darkSurface, amount)),
      base,
      mix(base, white, 0.2),
      mix(base, white, 0.48),
      mix(base, white, 0.73),
    ];
  }

  return [
    mix(base, white, 0.98),
    mix(base, white, 0.95),
    mix(base, white, 0.9),
    mix(base, white, 0.84),
    mix(base, white, 0.75),
    mix(base, white, 0.64),
    mix(base, white, 0.5),
    mix(base, white, 0.31),
    base,
    mix(base, black, 0.1),
    mix(base, black, 0.2),
    mix(base, black, 0.31),
  ];
};

// Slate/gray scale tinted by the chosen color at low saturation, so
// backgrounds, the sidebar footer and panels follow the theme (green
// stays green) while text steps keep strong contrast in both modes:
// step 11 measures 8.5:1+ and step 12 14:1+ against step 1.
const createNeutralPalette = (color, isDark) => {
  const base = adjustSaturation(hexToRgb(color), 0.55);
  const white = { r: 255, g: 255, b: 255 };
  const black = { r: 0, g: 0, b: 0 };

  if (isDark) {
    const darkBase = { r: 16, g: 18, b: 20 };
    return [
      ...[0.93, 0.9, 0.86, 0.81, 0.75, 0.68, 0.58, 0.45].map(amount =>
        mix(base, darkBase, amount)
      ),
      ...[0.05, 0.22, 0.58, 0.84].map(amount => mix(base, white, amount)),
    ];
  }

  return [
    ...[0.985, 0.97, 0.94, 0.9, 0.85, 0.79, 0.7, 0.55].map(amount =>
      mix(base, white, amount)
    ),
    ...[0.18, 0.3, 0.52, 0.78].map(amount => mix(base, black, amount)),
  ];
};

const relativeLuminance = color => {
  const rgb = hexToRgb(color);
  const channels = [rgb.r, rgb.g, rgb.b].map(channel => {
    const normalized = channel / 255;
    return normalized <= 0.03928
      ? normalized / 12.92
      : ((normalized + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2];
};

export const getContrastRatio = (foreground, background = '#FFFFFF') => {
  const foregroundLuminance = relativeLuminance(foreground);
  const backgroundLuminance = relativeLuminance(background);
  const lighter = Math.max(foregroundLuminance, backgroundLuminance);
  const darker = Math.min(foregroundLuminance, backgroundLuminance);
  return (lighter + 0.05) / (darker + 0.05);
};

export const ensureAccessibleBrandColor = (color, background = '#FFFFFF') => {
  const normalized = normalizeHexColor(color);
  if (!normalized) return DEFAULT_THEME_SETTINGS.custom_brand_color;
  if (getContrastRatio(normalized, background) >= 4.5) return normalized;

  const target =
    background === '#FFFFFF'
      ? { r: 0, g: 0, b: 0 }
      : { r: 255, g: 255, b: 255 };
  const source = hexToRgb(normalized);
  for (let amount = 0.05; amount <= 0.8; amount += 0.05) {
    const candidate = rgbToHex(mix(source, target, amount));
    if (getContrastRatio(candidate, background) >= 4.5) return candidate;
  }
  return background === '#FFFFFF' ? '#000000' : '#FFFFFF';
};

export const normalizeThemeSettings = (uiSettings = {}) => {
  const cachedAppearance = LocalStorage.get(LOCAL_STORAGE_KEYS.COLOR_SCHEME);
  const fallbackAppearance = APPEARANCE_MODES.has(cachedAppearance)
    ? cachedAppearance
    : getDefaultThemeSettings().appearance_mode;
  const appearanceMode = APPEARANCE_MODES.has(uiSettings.appearance_mode)
    ? uiSettings.appearance_mode
    : fallbackAppearance;
  let requestedTheme =
    LEGACY_BRAND_THEMES[uiSettings.brand_theme] || uiSettings.brand_theme;
  // On the ATTO installation a saved Chatwoot mode is retired: the
  // visible brand is ATTO CRM, never Chatwoot.
  if (
    requestedTheme === 'chatwoot' &&
    ['ATTO CRM', 'ViperChat'].includes(installationConfig().INSTALLATION_NAME)
  ) {
    requestedTheme = 'viper';
  }
  const brandTheme = BRAND_THEMES.has(requestedTheme)
    ? requestedTheme
    : getDefaultThemeSettings().brand_theme;
  const brandIntensity = BRAND_INTENSITIES.has(uiSettings.brand_intensity)
    ? uiSettings.brand_intensity
    : getDefaultThemeSettings().brand_intensity;

  return {
    appearance_mode: appearanceMode,
    brand_theme: brandTheme,
    custom_brand_color:
      normalizeHexColor(uiSettings.custom_brand_color) ||
      getDefaultThemeSettings().custom_brand_color,
    custom_brand_color_dark:
      normalizeHexColor(uiSettings.custom_brand_color_dark) ||
      getDefaultThemeSettings().custom_brand_color_dark,
    custom_brand_color_dark_enabled:
      uiSettings.custom_brand_color_dark_enabled === true,
    brand_intensity: brandIntensity,
    bubble_color_mode: BUBBLE_COLOR_MODES.has(uiSettings.bubble_color_mode)
      ? uiSettings.bubble_color_mode
      : getDefaultThemeSettings().bubble_color_mode,
    recent_brand_colors: Array.isArray(uiSettings.recent_brand_colors)
      ? uiSettings.recent_brand_colors
          .map(normalizeHexColor)
          .filter(Boolean)
          .slice(0, 5)
      : [],
  };
};

export const resolveBrandColor = (settings, isDark = false) => {
  const normalized = normalizeThemeSettings(settings);
  if (normalized.brand_theme === 'custom') {
    return isDark && normalized.custom_brand_color_dark_enabled
      ? normalized.custom_brand_color_dark
      : normalized.custom_brand_color;
  }
  return BRAND_THEME_PRESETS[normalized.brand_theme][isDark ? 'dark' : 'light'];
};

// Stock logo paths shipped with the presets. An installation logo that
// differs from these was uploaded/linked by the owner (white label), so
// it must win over the mode preset in every mode; otherwise uploading a
// logo in ATTO/Chatwoot mode silently keeps showing the original.
const STOCK_BRAND_LOGOS = new Set([
  ...Object.values(BRAND_THEME_LOGOS).flatMap(logos => Object.values(logos)),
  // Retired Viper stock paths: never shown again, and an installation
  // still pointing at them counts as "no custom logo uploaded yet".
  '/brand-assets/logo.svg',
  '/brand-assets/logo_dark.svg',
  '/brand-assets/logo_thumbnail.svg',
]);

const customInstallationLogo = (globalConfig, variant) => {
  const configured = globalConfig[variant];
  if (configured && !STOCK_BRAND_LOGOS.has(configured)) return configured;
  // A custom favicon doubles as the small logo when no custom thumbnail
  // was uploaded (e.g. set only through the branding fields).
  if (variant === 'logoThumbnail') {
    const { favicon } = globalConfig;
    if (favicon && !STOCK_BRAND_LOGOS.has(favicon)) return favicon;
  }
  return null;
};

// Logo for the owner's white label first; without one, the chosen mode
// package decides (ATTO and Chatwoot carry their own embedded logos,
// Glow/Custom use the installation logo from the branding config).
export const resolveBrandLogo = (settings, globalConfig = {}, variant = 'logoThumbnail') => {
  const { brand_theme: brandTheme } = normalizeThemeSettings(settings);
  const installationLogo = STOCK_BRAND_LOGOS.has(globalConfig[variant])
    ? null
    : globalConfig[variant];
  return (
    customInstallationLogo(globalConfig, variant) ||
    BRAND_THEME_LOGOS[brandTheme]?.[variant] ||
    installationLogo ||
    BRAND_THEME_LOGOS.chatwoot[variant]
  );
};

export const applyBrandTheme = (settings = {}, isDark = false) => {
  const normalized = normalizeThemeSettings(settings);
  const color = resolveBrandColor(normalized, isDark);
  const palette = createPalette(
    color,
    isDark,
    normalized.brand_intensity,
    normalized.brand_theme === 'custom',
    normalized.brand_theme === 'viper' ? ATTO_DARK_BACKGROUND : null
  );
  const targets = [document.documentElement, document.body].filter(Boolean);

  const setThemeProperty = (property, value) => {
    targets.forEach(target => target.style.setProperty(property, value));
  };

  // ATTO keeps a real violet scale: copying the blue palette over
  // iris/violet was why the app looked flat blue next to the
  // installer's blue -> violet glow. Other modes keep one hue.
  const violetPalette =
    normalized.brand_theme === 'viper'
      ? createPalette(
          ATTO_VIOLET,
          isDark,
          normalized.brand_intensity,
          false,
          ATTO_DARK_BACKGROUND
        )
      : palette;

  palette.forEach((value, index) => {
    setThemeProperty(`--blue-${index + 1}`, rgbValue(value));
    setThemeProperty(`--iris-${index + 1}`, rgbValue(violetPalette[index]));
    setThemeProperty(
      `--violet-${index + 1}`,
      rgbValue(violetPalette[index])
    );
  });

  WOOT_STEPS.forEach((step, index) => {
    setThemeProperty(`--woot-${step}`, rgbValue(palette[index]));
  });

  setThemeProperty('--brand-color', rgbValue(palette[8]));
  setThemeProperty('--text-blue', rgbValue(palette[10]));
  setThemeProperty('--text-purple', rgbValue(violetPalette[10]));
  setThemeProperty(
    '--border-blue',
    `${rgbValue(palette[8]).replaceAll(' ', ', ')}, 0.5`
  );
  setThemeProperty('--solid-blue', rgbValue(palette[isDark ? 3 : 2]));
  setThemeProperty(
    '--solid-iris',
    rgbValue(violetPalette[isDark ? 5 : 3])
  );
  setThemeProperty(
    '--solid-purple',
    rgbValue(violetPalette[isDark ? 5 : 3])
  );
  // Primary-action gradient: step 11 keeps white writing at 4.5:1+
  // on both ends; non-ATTO modes get a flat same-hue gradient.
  setThemeProperty('--brand-gradient-start', rgbValue(palette[10]));
  setThemeProperty('--brand-gradient-end', rgbValue(violetPalette[10]));

  // Repaint the neutral surfaces from the chosen color so no fixed
  // navy blue survives in the sidebar footer, panels or borders when
  // the theme is green (or any other color). The ATTO mode keeps its
  // approved navy surfaces from the stylesheet, so switching back to
  // it removes every inline neutral instead of leaving a tint behind.
  let neutralBackground = null;
  if (normalized.brand_theme === 'viper') {
    targets.forEach(target =>
      NEUTRAL_SURFACE_VARIABLES.forEach(variable =>
        target.style.removeProperty(variable)
      )
    );
  } else {
    const neutral = createNeutralPalette(color, isDark);
    const commaValue = (value, alpha) =>
      `${rgbValue(value).replaceAll(' ', ', ')}, ${alpha}`;
    neutral.forEach((value, index) => {
      setThemeProperty(`--slate-${index + 1}`, rgbValue(value));
      setThemeProperty(`--gray-${index + 1}`, rgbValue(value));
    });
    neutralBackground = isDark ? neutral[1] : neutral[2];
    setThemeProperty('--background-color', rgbValue(neutralBackground));
    setThemeProperty('--surface-1', rgbValue(isDark ? neutral[1] : neutral[0]));
    setThemeProperty('--surface-2', rgbValue(isDark ? neutral[2] : neutral[1]));
    setThemeProperty('--surface-active', rgbValue(neutral[3]));
    setThemeProperty(
      '--background-input-box',
      commaValue(neutral[isDark ? 11 : 8], isDark ? 0.04 : 0.05)
    );
    setThemeProperty('--border-container', rgbValue(neutral[3]));
    setThemeProperty('--border-strong', rgbValue(neutral[5]));
    setThemeProperty('--border-weak', rgbValue(neutral[3]));
    setThemeProperty('--solid-1', rgbValue(isDark ? neutral[2] : neutral[0]));
    setThemeProperty('--solid-2', rgbValue(isDark ? neutral[3] : neutral[1]));
    setThemeProperty('--solid-3', rgbValue(isDark ? neutral[4] : neutral[2]));
    setThemeProperty('--solid-active', rgbValue(neutral[3]));
    setThemeProperty(
      '--card-color',
      rgbValue(isDark ? neutral[3] : neutral[0])
    );
    setThemeProperty(
      '--button-color',
      rgbValue(isDark ? neutral[3] : neutral[0])
    );
    setThemeProperty('--label-background', rgbValue(neutral[2]));
    setThemeProperty('--alpha-1', commaValue(neutral[4], isDark ? 0.8 : 0.35));
    setThemeProperty('--alpha-2', commaValue(neutral[5], isDark ? 0.35 : 0.25));
    setThemeProperty('--alpha-3', commaValue(neutral[2], 0.96));
    setThemeProperty(
      '--overlay',
      commaValue(
        mix(hexToRgb(color), { r: 0, g: 0, b: 0 }, 0.85),
        isDark ? 0.55 : 0.12
      )
    );
  }

  // Legacy palette class name for the ATTO mode (kept so saved markup and
  // stylesheets keep matching); the inline palette above paints the
  // actual ATTO colors over it. The class must follow the chosen mode so
  // no residue survives on surfaces the inline palette does not override
  // (mobile edges).
  document.documentElement.classList.toggle(
    'brand-viper',
    normalized.brand_theme === 'viper'
  );
  document.body?.classList.toggle(
    'brand-viper',
    normalized.brand_theme === 'viper'
  );

  // Mobile browser bars (top and bottom) are painted from theme-color;
  // create the meta when the layout did not render one.
  let themeColorMeta = document.querySelector('meta[name="theme-color"]');
  if (!themeColorMeta && document.head) {
    themeColorMeta = document.createElement('meta');
    themeColorMeta.setAttribute('name', 'theme-color');
    document.head.appendChild(themeColorMeta);
  }
  themeColorMeta?.setAttribute('content', color);

  // Overscroll and safe-area edges show the html/body background, which
  // had no color at all. Paint it with the app background so the exterior
  // of the page follows light/dark instead of a leftover brand color.
  const pageBackground =
    normalized.brand_theme === 'viper'
      ? isDark
        ? ATTO_DARK_BACKGROUND
        : '#EEF3FF'
      : rgbToHex(neutralBackground);
  targets.forEach(target => {
    target.style.backgroundColor = pageBackground;
    // Installer glow behind the app edges: violet top-right, blue
    // top-left, stronger on navy and a whisper on light so text and
    // cards keep their contrast.
    target.style.backgroundImage =
      normalized.brand_theme === 'viper'
        ? `radial-gradient(900px 480px at 85% -10%, rgba(139, 92, 246, ${isDark ? 0.2 : 0.1}), transparent 60%), radial-gradient(800px 460px at -10% 0%, rgba(59, 130, 246, ${isDark ? 0.18 : 0.1}), transparent 55%)`
        : '';
  });
};

export const clearBrandTheme = () => {
  [document.documentElement, document.body].filter(Boolean).forEach(target => {
    THEME_COLOR_VARIABLES.forEach(variable =>
      target.style.removeProperty(variable)
    );
    target.style.backgroundImage = '';
  });
};

export const setColorTheme = (isOSOnDarkMode, settings = {}) => {
  const normalized = normalizeThemeSettings(settings);
  LocalStorage.set(LOCAL_STORAGE_KEYS.COLOR_SCHEME, normalized.appearance_mode);
  const isDark =
    (normalized.appearance_mode === 'auto' && isOSOnDarkMode) ||
    normalized.appearance_mode === 'dark';

  document.body.classList.toggle('dark', isDark);
  document.documentElement.classList.toggle('dark', isDark);
  document.documentElement.style.setProperty(
    'color-scheme',
    isDark ? 'dark' : 'light'
  );
  applyBrandTheme(normalized, isDark);

  return isDark;
};
