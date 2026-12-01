public with sharing class BookingStatementController {
    public Opportunity opp { get; private set; }
    public List<Installement__c> installments { get; private set; }
    public Decimal totalPaid { get; private set; }
    public Decimal remainingBalance { get; private set; }

    public BookingStatementController(ApexPages.StandardController stdController) {
        Id oppId = stdController.getId();
        
        // Query Opportunity details
        this.opp = [
            SELECT Id, Name, Amount, Account.Name, CloseDate, StageName
            FROM Opportunity
            WHERE Id = :oppId
            LIMIT 1
        ];

        // Query Installment records ordered by Due Date
        this.installments = [
            SELECT Id, Name, Amount__c, Due_Date__c, Status__c, Paid_Date__c
            FROM Installement__c
            WHERE Booking__c = :oppId
            ORDER BY Due_Date__c ASC
        ];

        // Calculate Paid vs Remaining totals
        this.totalPaid = 0;
        for (Installement__c inst : this.installments) {
            if (inst.Status__c == 'Paid' && inst.Amount__c != null) {
                this.totalPaid += inst.Amount__c;
            }
        }

        Decimal totalAmount = (this.opp.Amount != null) ? this.opp.Amount : 0;
        this.remainingBalance = totalAmount - this.totalPaid;
    }
}
