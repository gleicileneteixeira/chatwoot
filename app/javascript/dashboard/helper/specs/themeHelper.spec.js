import {
  applyBrandTheme,
  ensureAccessibleBrandColor,
  getContrastRatio,
  normalizeThemeSettings,
  resolveBrandLogo,
  setColorTheme,
} from 'dashboard/helper/themeHelper.js';
import { LocalStorage } from 'shared/helpers/localStorage';

vi.mock('shared/helpers/localStorage');

describe('themeHelper', () => {
  beforeEach(() => {
    LocalStorage.get.mockReturnValue(undefined);
    document.body.classList.remove('dark');
    document.documentElement.classList.remove('dark');
    document.documentElement.removeAttribute('style');
    document.body.removeAttribute('style');
  });

  describe('setColorTheme', () => {
    it('uses the user appearance preference', () => {
      setColorTheme(true, { appearance_mode: 'light' });

      expect(document.body.classList.contains('dark')).toBe(false);
      expect(document.documentElement.style.colorScheme).toBe('light');
    });

    it('uses the operating system preference in automatic mode', () => {
      setColorTheme(true, { appearance_mode: 'auto' });

      expect(document.body.classList.contains('dark')).toBe(true);
      expect(document.documentElement.classList.contains('dark')).toBe(true);
      expect(document.documentElement.style.colorScheme).toBe('dark');
    });

    it('keeps compatibility with the cached appearance preference', () => {
      LocalStorage.get.mockReturnValue('dark');

      setColorTheme(false);

      expect(document.body.classList.contains('dark')).toBe(true);
    });

    it('updates the brand palette variables', () => {
      setColorTheme(false, {
        appearance_mode: 'light',
        brand_theme: 'glow',
      });

      expect(
        document.documentElement.style.getPropertyValue('--brand-color')
      ).toBe('124 58 237');
      expect(document.documentElement.style.getPropertyValue('--blue-9')).toBe(
        '124 58 237'
      );
    });
  });

  describe('normalizeThemeSettings', () => {
    it('uses Chatwoot as the default brand on a fresh installation', () => {
      window.globalConfig = {};
      expect(normalizeThemeSettings({})).toMatchObject({
        appearance_mode: 'auto',
        brand_theme: 'chatwoot',
        brand_intensity: 'balanced',
        bubble_color_mode: 'channel',
      });
      expect(
        normalizeThemeSettings({ bubble_color_mode: 'system' })
          .bubble_color_mode
      ).toBe('system');
      expect(
        normalizeThemeSettings({ bubble_color_mode: 'rainbow' })
          .bubble_color_mode
      ).toBe('channel');
    });

    it('keeps the ATTO mode as default on ATTO and legacy ViperChat installations', () => {
      window.globalConfig = { INSTALLATION_NAME: 'ATTO CRM' };
      expect(normalizeThemeSettings({}).brand_theme).toBe('viper');
      window.globalConfig = { INSTALLATION_NAME: 'ViperChat' };
      expect(normalizeThemeSettings({}).brand_theme).toBe('viper');
    });

    it('does not resurrect the retired Viper brown as a custom color', () => {
      window.globalConfig = {
        INSTALLATION_NAME: 'ATTO CRM',
        BRAND_COLOR: '#6F3935',
      };
      const settings = normalizeThemeSettings({});
      expect(settings.brand_theme).toBe('viper');
      expect(settings.custom_brand_color).toBe('#3B82F6');
    });

    it('retires a saved Chatwoot mode on the ATTO installation', () => {
      window.globalConfig = { INSTALLATION_NAME: 'ATTO CRM' };
      expect(
        normalizeThemeSettings({ brand_theme: 'chatwoot' }).brand_theme
      ).toBe('viper');
    });

    it('maps the legacy original theme to Chatwoot', () => {
      expect(
        normalizeThemeSettings({ brand_theme: 'original' }).brand_theme
      ).toBe('chatwoot');
    });

    it('normalizes colors and limits recent colors', () => {
      const settings = normalizeThemeSettings({
        brand_theme: 'custom',
        custom_brand_color: '#abc',
        recent_brand_colors: [
          '#111111',
          '#222222',
          '#333333',
          '#444444',
          '#555555',
          '#666666',
          'invalid',
        ],
      });

      expect(settings.custom_brand_color).toBe('#AABBCC');
      expect(settings.recent_brand_colors).toHaveLength(5);
    });
  });

  describe('brand accessibility', () => {
    it('adjusts a color that has insufficient contrast with white', () => {
      const adjusted = ensureAccessibleBrandColor('#FFF000');

      expect(getContrastRatio(adjusted, '#FFFFFF')).toBeGreaterThanOrEqual(4.5);
    });

    it('keeps an already accessible color', () => {
      expect(ensureAccessibleBrandColor('#6F3935')).toBe('#6F3935');
    });

    it('applies a custom dark color when dark mode is active', () => {
      applyBrandTheme(
        {
          brand_theme: 'custom',
          custom_brand_color: '#112233',
          custom_brand_color_dark: '#AABBCC',
          custom_brand_color_dark_enabled: true,
        },
        true
      );

      expect(
        document.documentElement.style.getPropertyValue('--brand-color')
      ).toBe('170 187 204');
      expect(document.body.style.getPropertyValue('--brand-color')).toBe(
        '170 187 204'
      );
    });

    it('drops the forced Viper palette class and paints mobile edges with the chosen mode', () => {
      document.documentElement.classList.add('brand-viper');
      document
        .querySelector('meta[name="theme-color"]')
        ?.remove();

      applyBrandTheme({ brand_theme: 'chatwoot' }, false);

      expect(document.documentElement.classList.contains('brand-viper')).toBe(
        false
      );
      expect(
        document
          .querySelector('meta[name="theme-color"]')
          ?.getAttribute('content')
      ).toBe('#1F6FEB');
      expect(document.documentElement.style.backgroundColor).toBe(
        'rgb(244, 247, 251)'
      );

      applyBrandTheme({ brand_theme: 'viper' }, false);
      expect(document.documentElement.classList.contains('brand-viper')).toBe(
        true
      );
      expect(
        document
          .querySelector('meta[name="theme-color"]')
          ?.getAttribute('content')
      ).toBe('#3B82F6');
    });

    it('paints the ATTO blue to violet installer glow in both themes', () => {
      applyBrandTheme({ brand_theme: 'viper' }, false);
      expect(document.documentElement.style.getPropertyValue('--blue-9')).toBe(
        '59 130 246'
      );
      expect(
        document.documentElement.style.getPropertyValue('--violet-9')
      ).toBe('139 92 246');
      expect(
        document.documentElement.style.getPropertyValue('--text-purple')
      ).toBe('111 74 197');
      expect(
        document.documentElement.style.getPropertyValue(
          '--brand-gradient-start'
        )
      ).toBe('47 104 197');
      expect(
        document.documentElement.style.getPropertyValue('--brand-gradient-end')
      ).toBe('111 74 197');
      expect(document.documentElement.style.backgroundImage).toContain(
        'rgba(139, 92, 246, 0.1)'
      );

      applyBrandTheme({ brand_theme: 'viper' }, true);
      expect(
        document.documentElement.style.getPropertyValue('--text-purple')
      ).toBe('195 170 250');
      expect(document.documentElement.style.backgroundImage).toContain(
        'rgba(139, 92, 246, 0.2)'
      );
    });

    it('paints ATTO dark edges navy', () => {
      applyBrandTheme({ brand_theme: 'viper' }, true);
      expect(document.documentElement.style.backgroundColor).toBe(
        'rgb(11, 18, 32)'
      );
    });

    it('lets an uploaded white-label logo win over the mode preset', () => {
      const globalConfig = {
        logoThumbnail: '/rails/active_storage/blobs/minha-logo.png',
        favicon: '/rails/active_storage/blobs/meu-favicon.png',
      };

      expect(
        resolveBrandLogo({ brand_theme: 'chatwoot' }, globalConfig)
      ).toBe('/rails/active_storage/blobs/minha-logo.png');
      expect(resolveBrandLogo({ brand_theme: 'viper' }, globalConfig)).toBe(
        '/rails/active_storage/blobs/minha-logo.png'
      );
    });

    it('keeps the mode logo when the installation still uses stock paths', () => {
      const globalConfig = {
        logoThumbnail: '/brand-assets/logo_thumbnail_chatwoot.svg',
        favicon: '',
      };

      expect(
        resolveBrandLogo({ brand_theme: 'chatwoot' }, globalConfig)
      ).toBe('/brand-assets/logo_thumbnail_chatwoot.svg');
      // ATTO carries its embedded logo: without an upload it shows
      // ATTO, never Chatwoot or the retired Viper path.
      expect(resolveBrandLogo({ brand_theme: 'viper' }, globalConfig)).toBe(
        '/brand-assets/logo_thumbnail_atto.svg'
      );
      expect(
        resolveBrandLogo(
          { brand_theme: 'viper' },
          { logoThumbnail: '/brand-assets/logo_thumbnail.svg', favicon: '' }
        )
      ).toBe('/brand-assets/logo_thumbnail_atto.svg');
    });

    it('uses a custom favicon as the small logo without a custom thumbnail', () => {
      const globalConfig = {
        logoThumbnail: '/brand-assets/logo_thumbnail_chatwoot.svg',
        favicon: '/rails/active_storage/blobs/meu-favicon.png',
      };

      expect(
        resolveBrandLogo({ brand_theme: 'chatwoot' }, globalConfig)
      ).toBe('/rails/active_storage/blobs/meu-favicon.png');
    });

    it('keeps custom dark surfaces visibly tinted instead of mixing them with pure black', () => {
      applyBrandTheme(
        {
          brand_theme: 'custom',
          custom_brand_color: '#00A86B',
        },
        true
      );

      expect(document.documentElement.style.getPropertyValue('--blue-3')).toBe(
        '12 72 51'
      );
      expect(document.documentElement.style.getPropertyValue('--woot-75')).toBe(
        '12 72 51'
      );
    });

    it('paints neutral surfaces and the footer background with the chosen green, never fixed navy', () => {
      applyBrandTheme(
        { brand_theme: 'custom', custom_brand_color: '#00A86B' },
        true
      );

      // Sidebar/footer use --background-color; panels and borders use
      // the slate/surface steps. All must carry the green tint.
      expect(
        document.documentElement.style.getPropertyValue('--background-color')
      ).toBe('19 30 28');
      expect(document.documentElement.style.getPropertyValue('--slate-1')).toBe(
        '18 26 26'
      );
      expect(
        document.documentElement.style.getPropertyValue('--surface-1')
      ).toBe('19 30 28');
      expect(document.body.style.getPropertyValue('--background-color')).toBe(
        '19 30 28'
      );
      expect(document.documentElement.style.backgroundColor).toBe(
        'rgb(19, 30, 28)'
      );

      applyBrandTheme(
        { brand_theme: 'custom', custom_brand_color: '#00A86B' },
        false
      );
      expect(
        document.documentElement.style.getPropertyValue('--background-color')
      ).toBe('242 248 246');
      expect(document.documentElement.style.backgroundColor).toBe(
        'rgb(242, 248, 246)'
      );
    });

    it('removes the tinted neutrals when switching back to the ATTO mode', () => {
      applyBrandTheme(
        { brand_theme: 'custom', custom_brand_color: '#00A86B' },
        true
      );
      applyBrandTheme({ brand_theme: 'viper' }, true);

      expect(
        document.documentElement.style.getPropertyValue('--background-color')
      ).toBe('');
      expect(document.documentElement.style.getPropertyValue('--slate-1')).toBe(
        ''
      );
      expect(document.documentElement.style.backgroundColor).toBe(
        'rgb(11, 18, 32)'
      );
    });
  });
});
