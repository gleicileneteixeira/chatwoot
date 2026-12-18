const { slateDark } = require('@radix-ui/colors');
import { colors } from './theme/colors';
import { icons } from './theme/icons';
const defaultTheme = require('tailwindcss/defaultTheme');
const {
  iconsPlugin,
  getIconCollections,
} = require('@egoist/tailwindcss-icons');

const defaultSansFonts = [
  '-apple-system',
  'system-ui',
  'BlinkMacSystemFont',
  '"Segoe UI"',
  'Roboto',
  '"Helvetica Neue"',
  'Tahoma',
  'Arial',
  'sans-serif !important',
];

const tailwindConfig = {
  darkMode: 'class',
  content: [
    './enterprise/app/views/**/*.erb',
    './app/javascript/widget/**/*.vue',
    './app/javascript/v3/**/*.vue',
    './app/javascript/dashboard/**/*.vue',
    './app/javascript/portal/**/*.vue',
    './app/javascript/shared/**/*.vue',
    './app/javascript/survey/**/*.vue',
    './app/javascript/dashboard/components-next/**/*.vue',
    './app/javascript/dashboard/helper/**/*.js',
    './app/javascript/dashboard/composables/**/*.js',
    './app/javascript/dashboard/components-next/**/*.js',
    './app/javascript/dashboard/routes/dashboard/**/**/*.js',
    './app/views/**/*.erb',
  ],
  theme: {
    extend: {
      fontFamily: {
        sans: defaultSansFonts,
        inter: ['Inter', ...defaultSansFonts],
        interDisplay: ['InterDisplay', ...defaultSansFonts],
      },
      // ATTO preview geometry (owner-approved 2026-12-18): soft
      // 12-16px corners everywhere a component already asked for
      // lg/xl, without growing any card or row.
      borderRadius: {
        md: '0.625rem',
        lg: '0.75rem',
        xl: '1rem',
        '2xl': '1.25rem',
      },
      // Soft blue-tinted shadows from the preview instead of flat gray.
      boxShadow: {
        sm: '0 1px 2px rgb(11 18 32 / 0.06), 0 4px 14px rgb(59 130 246 / 0.08)',
        DEFAULT:
          '0 1px 3px rgb(11 18 32 / 0.08), 0 8px 24px rgb(59 130 246 / 0.10)',
        md: '0 2px 6px rgb(11 18 32 / 0.08), 0 12px 32px rgb(59 130 246 / 0.12)',
        lg: '0 4px 12px rgb(11 18 32 / 0.10), 0 18px 48px rgb(99 102 241 / 0.16)',
        xl: '0 8px 20px rgb(11 18 32 / 0.12), 0 24px 64px rgb(99 102 241 / 0.20)',
      },
      fontWeight: {
        420: '420',
        440: '440',
        460: '460',
        520: '520',
        620: '620',
      },
      typography: {
        bubble: {
          css: {
            color: 'rgb(var(--slate-12))',
            lineHeight: '1.6',
            fontSize: '14px',
            '*': {
              '&:first-child': {
                marginTop: '0',
              },
            },
            overflowWrap: 'anywhere',

            strong: {
              color: 'rgb(var(--slate-12))',
              fontWeight: '700',
            },

            b: {
              color: 'rgb(var(--slate-12))',
              fontWeight: '700',
            },

            h1: {
              color: 'rgb(var(--slate-12))',
              fontWeight: '700',
              fontSize: '1.25rem',
              '&:first-child': {
                marginTop: '0',
              },
            },
            h2: {
              color: 'rgb(var(--slate-12))',
              fontWeight: '700',
              fontSize: '1rem',
              '&:first-child': {
                marginTop: '0',
              },
            },
            h3: {
              color: 'rgb(var(--slate-12))',
              fontWeight: '700',
              fontSize: '1rem',
              '&:first-child': {
                marginTop: '0',
              },
            },
            hr: {
              marginTop: '1.5em',
              marginBottom: '1.5em',
            },
            a: {
              color: 'rgb(var(--slate-12))',
              textDecoration: 'underline',
            },
            ul: {
              paddingInlineStart: '0',
              listStylePosition: 'inside',
            },
            ol: {
              paddingInlineStart: '0',
              listStylePosition: 'inside',
            },
            'ul > li': {
              marginBlockEnd: '0.5em',
              listStyleType: 'disc',
              paddingInlineStart: '1.5em',
              textIndent: '-1.5em',
            },
            'ol > li': {
              marginBlockEnd: '0.5em',
              listStyleType: 'decimal',
              paddingInlineStart: '1.5em',
              textIndent: '-1.5em',
            },
            'li > p:first-child': {
              display: 'inline',
            },
            'li > *': {
              textIndent: '0',
            },
            blockquote: {
              color: 'rgb(var(--slate-11))',
              borderLeft: `4px solid rgb(var(--black-alpha-1))`,
              paddingLeft: '1em',
              '[dir="rtl"] &': {
                borderLeft: 'none',
                paddingLeft: '0',
                borderRight: `4px solid rgb(var(--black-alpha-1))`,
                paddingRight: '1em',
              },
              '[dir="ltr"] &': {
                borderRight: 'none',
                paddingRight: '0',
              },
            },
            code: {
              backgroundColor: 'rgb(var(--alpha-3))',
              color: 'rgb(var(--slate-11))',
              padding: '0.2em 0.4em',
              borderRadius: '4px',
              fontSize: '0.95em',
              '&::before': {
                content: `none`,
              },
              '&::after': {
                content: `none`,
              },
            },
            pre: {
              backgroundColor: 'rgb(var(--alpha-3))',
              padding: '1em',
              borderRadius: '6px',
              overflowX: 'auto',
            },
            table: {
              width: '100%',
              borderCollapse: 'collapse',
            },
            th: {
              padding: '0.75em',
              color: 'rgb(var(--slate-12))',
              border: `none`,
              textAlign: 'start',
              fontWeight: '600',
            },
            tr: {
              border: `none`,
            },
            td: {
              padding: '0.75em',
              border: `none`,
            },
            img: {
              maxWidth: '100%',
              height: 'auto',
              marginTop: 'unset',
              marginBottom: 'unset',
            },
          },
        },
      },
    },
    screens: {
      xs: '480px',
      sm: '640px',
      md: '768px',
      lg: '1024px',
      xl: '1280px',
      '2xl': '1536px',
      '3xl': '1900px',
    },
    fontSize: {
      ...defaultTheme.fontSize,
      xxs: '0.625rem',
    },
    colors: {
      transparent: 'transparent',
      white: '#fff',
      'modal-backdrop-light': 'rgba(0, 0, 0, 0.4)',
      'modal-backdrop-dark': 'rgba(0, 0, 0, 0.6)',
      current: 'currentColor',
      ...colors,
      body: slateDark.slate7,
    },
    keyframes: {
      ...defaultTheme.keyframes,
      wiggle: {
        '0%': { transform: 'translateX(0)' },
        '15%': { transform: 'translateX(0.375rem)' },
        '30%': { transform: 'translateX(-0.375rem)' },
        '45%': { transform: 'translateX(0.375rem)' },
        '60%': { transform: 'translateX(-0.375rem)' },
        '75%': { transform: 'translateX(0.375rem)' },
        '90%': { transform: 'translateX(-0.375rem)' },
        '100%': { transform: 'translateX(0)' },
      },
      'fade-in-up': {
        '0%': { opacity: 0, transform: 'translateY(0.5rem)' },
        '100%': { opacity: 1, transform: 'translateY(0)' },
      },
      'loader-pulse': {
        '0%': { opacity: 0.4 },
        '50%': { opacity: 1 },
        '100%': { opacity: 0.4 },
      },
      'card-select': {
        '0%, 100%': {
          transform: 'translateX(0)',
        },
        '50%': {
          transform: 'translateX(1px)',
        },
      },
      // Ícones animados do menu lateral no hover (estilo Muse):
      // leves, uma vez por passagem do mouse, só com motion-safe.
      'sidebar-chat': {
        '0%, 100%': { transform: 'rotate(0deg)' },
        '25%': { transform: 'rotate(-10deg)' },
        '55%': { transform: 'rotate(8deg)' },
        '80%': { transform: 'rotate(-4deg)' },
      },
      'sidebar-search': {
        '0%, 100%': { transform: 'rotate(0deg) scale(1)' },
        '40%': { transform: 'rotate(24deg) scale(1.12)' },
        '75%': { transform: 'rotate(-14deg) scale(1.06)' },
      },
      'sidebar-wave': {
        '0%, 100%': { transform: 'translateY(0) rotate(0deg)' },
        '35%': { transform: 'translateY(-2px) rotate(-6deg)' },
        '70%': { transform: 'translateY(0) rotate(5deg)' },
      },
      'sidebar-columns': {
        '0%, 100%': { transform: 'translateX(0)' },
        '30%': { transform: 'translateX(-2px)' },
        '65%': { transform: 'translateX(2px)' },
      },
      'sidebar-flag': {
        '0%, 100%': { transform: 'rotate(0deg) skewY(0deg)' },
        '30%': { transform: 'rotate(-7deg) skewY(-5deg)' },
        '65%': { transform: 'rotate(5deg) skewY(4deg)' },
      },
      'sidebar-bounce': {
        '0%, 100%': { transform: 'translateY(0)' },
        '40%': { transform: 'translateY(-3px)' },
        '70%': { transform: 'translateY(1px)' },
      },
      'sidebar-tag': {
        '0%, 100%': { transform: 'rotate(0deg)' },
        '35%': { transform: 'rotate(-16deg)' },
        '70%': { transform: 'rotate(10deg)' },
      },
      'sidebar-clock': {
        '0%, 100%': { transform: 'rotate(0deg)' },
        '100%': { transform: 'rotate(360deg)' },
      },
      'sidebar-gear': {
        '0%': { transform: 'rotate(0deg)' },
        '100%': { transform: 'rotate(180deg)' },
      },
      'sidebar-bell': {
        '0%, 100%': { transform: 'rotate(0deg)' },
        '25%': { transform: 'rotate(14deg)' },
        '55%': { transform: 'rotate(-12deg)' },
        '80%': { transform: 'rotate(6deg)' },
      },
      shake: {
        '0%, 100%': { transform: 'translateX(0)' },
        '25%': { transform: 'translateX(0.234375rem)' },
        '50%': { transform: 'translateX(-0.234375rem)' },
        '75%': { transform: 'translateX(0.234375rem)' },
      },
    },
    animation: {
      ...defaultTheme.animation,
      wiggle: 'wiggle 0.5s ease-in-out',
      'fade-in-up': 'fade-in-up 0.3s ease-out',
      'loader-pulse': 'loader-pulse 1.5s cubic-bezier(0.4, 0, 0.6, 1) infinite',
      'card-select': 'card-select 0.25s ease-in-out',
      'sidebar-chat': 'sidebar-chat 0.6s ease-in-out',
      'sidebar-search': 'sidebar-search 0.6s ease-in-out',
      'sidebar-wave': 'sidebar-wave 0.6s ease-in-out',
      'sidebar-columns': 'sidebar-columns 0.55s ease-in-out',
      'sidebar-flag': 'sidebar-flag 0.6s ease-in-out',
      'sidebar-bounce': 'sidebar-bounce 0.55s ease-in-out',
      'sidebar-tag': 'sidebar-tag 0.6s ease-in-out',
      'sidebar-clock': 'sidebar-clock 0.8s ease-in-out',
      'sidebar-gear': 'sidebar-gear 0.7s ease-in-out',
      'sidebar-bell': 'sidebar-bell 0.65s ease-in-out',
      shake: 'shake 0.3s ease-in-out 0s 2',
    },
  },
  plugins: [
    // eslint-disable-next-line
    require('@tailwindcss/typography'),
    iconsPlugin({
      collections: {
        woot: { icons },
        ...getIconCollections([
          'lucide',
          'logos',
          'ri',
          'ph',
          'material-symbols',
          'teenyicons',
          'fluent',
        ]),
      },
    }),
  ],
};

module.exports = tailwindConfig;
