// The guide's topics. Each step points at an element marked data-guide="…"
// on a page matched by `on`. A step with `click` moves on by pressing it; one
// marked `optional` is skipped if its element isn't on screen.
const SKIP = { optional: true };

export function topics({ groupId } = {}) {
  const group = groupId ? `/groups/${groupId}` : null;

  return [
    {
      id: 'add',
      title: 'Add an expense',
      blurb: 'Anything you paid for, or someone paid for you.',
      steps: [
        { target: 'add', text: 'Tap + to add an expense, from any screen.', click: true },
        { target: 'expense-amount', text: 'How much, and in what currency. Change it here if you paid abroad.' },
        { target: 'expense-installments', text: 'Date, category, hold and installments are optional.' },
        { target: 'expense-where', text: 'Which group it belongs to. Pick No group for your own spending, or to split with a friend.', ...SKIP },
        { target: 'expense-next', text: 'Next, choose who paid and how it’s split. Equal is the default.', ...SKIP },
      ],
    },
    {
      id: 'owes',
      title: 'See who owes who',
      blurb: 'One total per person, across every group.',
      visit: '/',
      steps: [
        { on: /^\/$/, target: 'people', text: 'Everyone you owe, or who owes you, added up. Tap a person to see where it comes from.' },
        { on: /^\/$/, text: 'Balances, in the menu, has the full picture group by group.' },
      ],
    },
    {
      id: 'receipt',
      title: 'Ask someone to pay',
      blurb: 'A simple receipt you can share as a PDF.',
      visit: '/',
      steps: [
        { on: /^\/$/, target: 'people', text: 'Tap a person, then See receipt. It lists what they owe for, what comes off, and the total.' },
        { on: /^\/$/, text: 'On the receipt, Download PDF or Share sends it to them however you like.' },
      ],
    },
    group && {
      id: 'settle',
      title: 'Settle up',
      blurb: 'Who pays whom, in as few payments as possible.',
      visit: `${group}/balances`,
      steps: [
        { on: /^\/groups\/\d+\/balances$/, target: 'settle-up', text: 'When it’s time to pay, Settle up works out the fewest payments.', click: true },
        { on: /settle_up/, target: 'settle-modes', text: 'Pay each currency on its own, or turn everything into one currency.', ...SKIP },
        { on: /settle_up/, target: 'convert-list', text: 'Before anything is converted, every expense is listed with what it comes to.', ...SKIP },
        { on: /settle_up/, target: 'record-payment', text: 'When someone pays, record it here so everyone’s balance updates.', ...SKIP },
      ],
    },
    {
      id: 'currency',
      title: 'Spend in another currency',
      blurb: 'Your bank’s rate, or today’s.',
      steps: [
        { target: 'add', text: 'Add the expense in the currency you paid in.', click: true },
        { target: 'expense-amount', text: 'Pick the currency next to the amount. You’ll see roughly what it comes to in your group’s currency.' },
        { target: 'expense-rate', text: 'Once you pick another currency, a Rate field appears. Type your bank’s rate, or what it charged you, and the rate is worked out.', optional: true },
        { text: 'Leave it empty and settle-up uses the latest rate. Either way each expense is converted once and stays put.' },
      ],
    },
    {
      id: 'later',
      title: 'Hold it, or pay monthly',
      blurb: 'Add it now, count it later.',
      steps: [
        { target: 'add', text: 'Open a new expense.', click: true },
        { target: 'expense-hold', text: 'Hold adds it for everyone to see without anyone owing yet.', optional: true },
        { target: 'expense-installments', text: 'Installments splits a big purchase into monthly payments.' },
      ],
    },
    {
      id: 'groups',
      title: 'Groups',
      blurb: 'For a trip, a household, anything shared.',
      visit: '/groups',
      steps: [
        { on: /^\/groups$/, target: 'new-group', text: 'Make a group and invite people. Everything inside it is shared between them.', ...SKIP },
        group && { on: /^\/groups$/, text: 'Inside a group: its expenses, who owes who, payments, and an optional shared budget or fund.' },
      ].filter(Boolean),
    },
    group && {
      id: 'fund',
      title: 'Shared fund',
      blurb: 'One pot everyone pays into.',
      visit: group,
      steps: [
        { on: /^\/groups\/\d+$/, target: 'fund', text: 'A fund is a shared pot for the group, kept by one person. Everyone pays in, and expenses are paid out of it.' },
        { on: /^\/groups\/\d+$/, target: 'fund-pay-in', text: 'Pay into the fund when you put money in. It counts like any payment, so your balance updates.', ...SKIP },
        { on: /^\/groups\/\d+$/, text: 'When the fund pays for something, pick it as who paid on the expense. It pays, but never takes a share.' },
        { on: /^\/groups\/\d+$/, target: 'fund-fee', text: 'Bank or ATM fees go in as a fee. Share them out by spending, and each person covers them in line with what they spent.', ...SKIP },
      ],
    },
    group && {
      id: 'withdrawals',
      title: 'Cash withdrawals',
      blurb: 'Took out cash abroad? Keep the rate you really got.',
      visit: group,
      steps: [
        { on: /^\/groups\/\d+$/, target: 'withdrawal', text: 'Record what the bank took and the cash you got out, in their two currencies.', ...SKIP },
        { on: /^\/groups\/\d+$/, text: 'Nobody’s balance changes. The rate it works out to is suggested when you settle up, so whoever spends the cash shares the cost of changing it.' },
        { on: /^\/groups\/\d+$/, text: 'Put ATM and bank fees in separately. If the group has a fund, add them as a fee on it.' },
      ],
    },
    {
      id: 'budgets',
      title: 'Budgets',
      blurb: 'Keep your own spending in check.',
      visit: '/budgets',
      steps: [
        { on: /^\/budgets$/, target: 'new-budget', text: 'Set a budget once or on repeat. Tag your share of any expense to it.', ...SKIP },
        { on: /^\/budgets$/, text: 'A group can have a budget too, with each person setting their own amount.' },
      ],
    },
    {
      id: 'insights',
      title: 'Insights',
      blurb: 'Where your money went.',
      visit: '/insights',
      steps: [
        { on: /^\/insights$/, target: 'insights', text: 'What you paid and your share, then month by month, by category and by group.' },
      ],
    },
  ].filter(Boolean);
}

const KEY = 'onera:tour';

export const tourState = {
  read() {
    try {
      return JSON.parse(sessionStorage.getItem(KEY));
    } catch {
      return null;
    }
  },
  write(value) {
    sessionStorage.setItem(KEY, JSON.stringify(value));
  },
  clear() {
    sessionStorage.removeItem(KEY);
  },
};
