public class FinancialSummaryRollupService {

    static final Set<String> BANKING_TYPES = new Set<String>{
        'Checking', 'Savings', 'Cash Management Account'
    };
    static final Set<String> CREDIT_TYPES = new Set<String>{
        'Automotive Loan', 'Automotive Lease', 'Loan',
        'Mortgage', 'Credit Card', 'Home Equity Line of Credit'
    };
    static final Set<String> INVESTMENT_TYPES = new Set<String>{
        'Investment Account'
    };

    @InvocableMethod(label='Recalculate Financial Summary')
    public static void recalculate(List<Id> triggerIds) {
        recalculateAll();
    }

    public static void recalculateAll() {
        // Fetch FA types
        Map<Id, String> typeByFA = new Map<Id, String>();
        for (FinancialAccount fa : [SELECT Id, Type FROM FinancialAccount]) {
            typeByFA.put(fa.Id, fa.Type);
        }
        if (typeByFA.isEmpty()) return;

        // Aggregate balances per FA
        Map<Id, Decimal> balanceByFA = new Map<Id, Decimal>();
        for (AggregateResult ar : [
            SELECT FinancialAccountId faId, SUM(Amount) total
            FROM FinancialAccountBalance
            WHERE FinancialAccountId IN :typeByFA.keySet()
            GROUP BY FinancialAccountId
        ]) {
            balanceByFA.put((Id) ar.get('faId'), (Decimal) ar.get('total'));
        }
        if (balanceByFA.isEmpty()) return;

        // FA → Contacts via FinancialAccountParty
        Map<Id, Set<Id>> fasByContact = new Map<Id, Set<Id>>();
        for (FinancialAccountParty fap : [
            SELECT FinancialAccountId, ContactId
            FROM FinancialAccountParty
            WHERE FinancialAccountId IN :balanceByFA.keySet()
            AND ContactId != null
        ]) {
            if (!fasByContact.containsKey(fap.ContactId)) {
                fasByContact.put(fap.ContactId, new Set<Id>());
            }
            fasByContact.get(fap.ContactId).add(fap.FinancialAccountId);
        }
        if (fasByContact.isEmpty()) return;

        // Contact → individual Person Account
        Map<Id, Set<Id>> fasByAccount = new Map<Id, Set<Id>>();
        for (Contact c : [SELECT Id, AccountId FROM Contact WHERE Id IN :fasByContact.keySet()]) {
            if (c.AccountId == null) continue;
            if (!fasByAccount.containsKey(c.AccountId)) {
                fasByAccount.put(c.AccountId, new Set<Id>());
            }
            fasByAccount.get(c.AccountId).addAll(fasByContact.get(c.Id));
        }

        // Contact → Household Account via AccountContactRelation (IsIncludedInGroup = true)
        for (AccountContactRelation acr : [
            SELECT AccountId, ContactId
            FROM AccountContactRelation
            WHERE ContactId IN :fasByContact.keySet()
            AND IsIncludedInGroup = true
        ]) {
            if (!fasByAccount.containsKey(acr.AccountId)) {
                fasByAccount.put(acr.AccountId, new Set<Id>());
            }
            fasByAccount.get(acr.AccountId).addAll(fasByContact.get(acr.ContactId));
        }

        // Fetch existing AccountFinancialSummary records
        Map<Id, AccountFinancialSummary> existing = new Map<Id, AccountFinancialSummary>();
        for (AccountFinancialSummary afs : [
            SELECT Id, AccountId
            FROM AccountFinancialSummary
            WHERE AccountId IN :fasByAccount.keySet()
        ]) {
            existing.put(afs.AccountId, afs);
        }

        List<AccountFinancialSummary> toInsert = new List<AccountFinancialSummary>();
        List<AccountFinancialSummary> toUpdate = new List<AccountFinancialSummary>();
        Datetime now = Datetime.now();

        for (Id accountId : fasByAccount.keySet()) {
            Decimal totalBal = 0, bankDeposit = 0, credit = 0, investment = 0;
            Integer faCount = 0;

            for (Id faId : fasByAccount.get(accountId)) {
                Decimal bal = balanceByFA.get(faId);
                if (bal == null) continue;
                String faType = typeByFA.get(faId);
                totalBal += bal;
                faCount++;
                if (BANKING_TYPES.contains(faType)) {
                    bankDeposit += bal;
                } else if (CREDIT_TYPES.contains(faType)) {
                    credit += bal;
                } else if (INVESTMENT_TYPES.contains(faType)) {
                    investment += bal;
                }
            }

            Boolean isNew = !existing.containsKey(accountId);
            AccountFinancialSummary afs = isNew
                ? new AccountFinancialSummary(AccountId = accountId)
                : existing.get(accountId);

            afs.TotalFinancialAccountBal   = totalBal;
            afs.TotalBankDepositValue       = bankDeposit;
            afs.TotalOtsdCreditAmount       = credit;
            afs.TotalInvestmentValue        = investment;
            afs.TotalFinancialAccountCount  = faCount;
            afs.TotFinclAcctBalanceUpdtDt   = now;
            afs.TotalBankDepositValUpdtDt   = now;
            afs.TotalOtsdCreditAmtUpdtDt    = now;
            afs.TotalFinclAcctCountUpdtDt   = now;

            if (isNew) { toInsert.add(afs); } else { toUpdate.add(afs); }
        }

        if (!toUpdate.isEmpty()) Database.update(toUpdate, false, AccessLevel.SYSTEM_MODE);
        if (!toInsert.isEmpty()) Database.insert(toInsert, false, AccessLevel.SYSTEM_MODE);
    }
}