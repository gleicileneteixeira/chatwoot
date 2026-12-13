import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import AgentPermissionsHome from './Index.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/agent-permissions'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          redirect: to => {
            return { name: 'agent_permissions_list', params: to.params };
          },
        },
        {
          path: 'list',
          name: 'agent_permissions_list',
          component: AgentPermissionsHome,
          meta: {
            permissions: ['administrator'],
          },
        },
      ],
    },
  ],
};
