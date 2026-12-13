# Idiomas do Azoth

O app fala Português (Brasil), English (US) e English (UK). A pessoa escolhe em **Perfil → Preferências → Idioma**.

- `en-interface.json`: menus, botões, avisos, planos, fórum, admin, tutoriais do Stolas e textos de referência.
  Cada linha é `"texto em português": "texto em inglês"`. `{1}`, `{2}`… marcam partes que mudam (números, nomes).
- `en-licoes-tarot.json`, `en-licoes-cabala.json`, `en-licoes-astrologia.json`: o conteúdo das lições (próximas rodadas).
- O inglês britânico é gerado automaticamente a partir do americano (colour, centre, favourite, organise…).

Depois de editar um arquivo daqui:

```
node scripts/i18n-embed.mjs
npm run build
```

Texto que ainda não tem tradução aparece em português, sem quebrar nada.
