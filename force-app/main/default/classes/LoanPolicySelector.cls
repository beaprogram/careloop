/**
 * Reads the Loan_Policy__mdt record named Default. Values are invented demo values.
 * Custom metadata reads through getInstance do not count against SOQL limits.
 */
public inherited sharing class LoanPolicySelector {
    public static final String DEFAULT_POLICY = 'Default';

    @TestVisible
    private static Loan_Policy__mdt testOverride;

    public static Loan_Policy__mdt getDefault() {
        if (testOverride != null) {
            return testOverride;
        }
        Loan_Policy__mdt policy = Loan_Policy__mdt.getInstance(DEFAULT_POLICY);
        if (policy == null) {
            throw new CareLoopException('The Default loan policy is missing. Deploy customMetadata/Loan_Policy.Default.');
        }
        return policy;
    }

    public static Integer loanLengthDays() {
        Decimal value = getDefault().Loan_Length_Days__c;
        return value == null ? 28 : value.intValue();
    }

    public static Integer matchThreshold() {
        Decimal value = getDefault().Match_Threshold__c;
        return value == null ? 40 : value.intValue();
    }

    public static Integer maxCalloutAttempts() {
        Decimal value = getDefault().Max_Callout_Attempts__c;
        return value == null ? 3 : value.intValue();
    }
}
