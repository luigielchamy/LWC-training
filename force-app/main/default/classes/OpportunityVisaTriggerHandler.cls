public with sharing class OpportunityVisaTriggerHandler extends TriggerHandler implements ITriggerHandler {

    // Trigger context variables cast to Opportunity types
    private Map<Id, Opportunity> newMap;
    private Map<Id, Opportunity> oldMap;
    private List<Opportunity> triggerNew;
    private List<Opportunity> triggerOld;

    public OpportunityVisaTriggerHandler() {
        this.newMap     = (Map<Id, Opportunity>) Trigger.newMap;
        this.oldMap     = (Map<Id, Opportunity>) Trigger.oldMap;
        this.triggerNew = (List<Opportunity>) Trigger.new;
        this.triggerOld = (List<Opportunity>) Trigger.old;
    }

    // Static flag allowing tests or other processes to bypass this trigger
    public static Boolean TriggerDisabled = false;

    public Boolean isDisabled() {
        return TriggerDisabled;
    }

    public override void beforeInsert() {}

    public override void afterInsert() {
        // Delegate all insert evaluation and processing to the Service class.
        // Pass null for oldMap since there are no previous record versions on insert.
        VisaApiService.processOpportunitiesForVisa(this.triggerNew, null);
    }

    public override void beforeUpdate() {}

    public override void afterUpdate() {
        // Delegate all update evaluation and processing to the Service class.
        // Pass both new records and oldMap so the service can detect field changes.
        VisaApiService.processOpportunitiesForVisa(this.triggerNew, this.oldMap);
    }

    public override void beforeDelete() {}
    public override void afterDelete() {}
    public override void afterUnDelete() {}
}
