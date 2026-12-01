trigger OpportunityVisaTrigger on Opportunity (after insert, after update) {
    new OpportunityVisaTriggerHandler().run();
}
