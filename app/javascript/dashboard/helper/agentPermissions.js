import { getCurrentAccount } from './permissionsHelper';

// Permissões do atendente (Configurações > Permissões do atendente).
// As abas são as do menu lateral, mais Grupos, que é a guia dentro de
// Conversas. Sem configuração salva, todas as abas ficam liberadas, do
// jeito que é hoje. Administradora nunca é restringida.
export const AGENT_PERMISSION_TABS = [
  'leads',
  'conversations',
  'groups',
  'contacts',
  'kanban',
  'schedules',
  'reports',
  'settings',
];

export const getAgentPermissions = (user, accountId) => {
  const account = getCurrentAccount(user, accountId) || {};
  if (account.role === 'administrator') return null;

  const settings = account.agent_permissions;
  if (!settings || !Array.isArray(settings.tabs)) return null;

  return settings;
};

export const isTabAllowed = (user, accountId, tab) => {
  const settings = getAgentPermissions(user, accountId);
  if (!settings) return true;

  return settings.tabs.includes(tab);
};

export const canDeleteDeals = (user, accountId) => {
  const account = getCurrentAccount(user, accountId) || {};
  if (account.role === 'administrator') return true;

  return account.agent_permissions?.can_delete_deals === true;
};

const CONVERSATION_ROUTES = [
  'home',
  'inbox_conversation',
  'conversation_mentions',
  'conversation_participating',
  'conversation_unattended',
  'conversation_through_mentions',
  'conversation_through_unattended',
  'conversation_through_inbox',
  'conversation_through_participating',
  'conversations_through_label',
  'conversations_through_team',
  'conversations_through_folders',
  'folder_conversations',
  'team_conversations',
  'inbox_dashboard',
  'label_conversations',
  'scheduled_messages',
];

// Qual aba a rota pertence. Rota fora das abas (notificações, busca,
// perfil) não é bloqueada por esta tela.
export const tabForRoute = route => {
  const name = route?.name || '';
  if (name === 'conversation_kanban') return 'leads';
  if (name === 'kanban_dashboard') return 'kanban';
  if (name === 'kanban_schedules') return 'schedules';
  if (CONVERSATION_ROUTES.includes(name)) return 'conversations';
  if (name.startsWith('contacts_') || name.startsWith('companies_')) {
    return 'contacts';
  }
  if (name.includes('_reports') || name.endsWith('_reports')) {
    return 'reports';
  }
  if (name.startsWith('profile_settings')) return null;
  if ((route?.path || '').includes('/settings')) return 'settings';

  return null;
};

const TAB_PATHS = {
  leads: 'conversation-kanban',
  conversations: 'dashboard',
  groups: 'dashboard',
  contacts: 'contacts',
  kanban: 'kanban',
  schedules: 'schedules',
  reports: 'reports/overview',
  settings: 'settings',
};

// Primeira aba liberada para onde mandar quem tentou abrir uma aba
// bloqueada. Relatórios só entra se a pessoa já podia abrir relatórios
// pelas regras de hoje, para não criar vai-e-volta de redirecionamento.
export const firstAllowedTabPath = (user, accountId, userPermissions = []) => {
  const settings = getAgentPermissions(user, accountId);
  const tabs = settings ? settings.tabs : AGENT_PERMISSION_TABS;
  const canOpenReports =
    userPermissions.includes('administrator') ||
    userPermissions.includes('report_manage');

  const tab = AGENT_PERMISSION_TABS.find(
    candidate =>
      tabs.includes(candidate) &&
      candidate !== 'groups' &&
      (candidate !== 'reports' || canOpenReports)
  );

  return `accounts/${accountId}/${TAB_PATHS[tab] || 'dashboard'}`;
};
