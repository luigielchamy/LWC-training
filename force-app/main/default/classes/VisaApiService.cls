public with sharing class VisaApiService {

    // API Name of the Named Credential configured in Salesforce Setup
    private static final String NAMED_CREDENTIAL = 'callout:Target_Org_API';

    /**
     * Evaluates execution context, filters eligible records, detects field changes,
     * and dispatches eligible Opportunity IDs to the asynchronous callout method.
     *
     * param newOpps List of new/updated Opportunity records (Trigger.new)
     * param oldMap  Map of old Opportunity versions (Trigger.oldMap), null on insert
     */
    public static void processOpportunitiesForVisa(List<Opportunity> newOpps, Map<Id, Opportunity> oldMap) {
        // 1. Guard Clause: Prevent "Future method cannot be called from a future or batch method" errors.
        // Also prevents infinite recursion when fetchVisaForOpportunities updates the Opportunity at the end.
        if (System.isFuture() || System.isBatch() || newOpps == null || newOpps.isEmpty()) {
            return;
        }

        Set<Id> oppIdsToProcess = new Set<Id>();

        // 2. Iterate through incoming records to determine which ones qualify for an API callout
        for (Opportunity opp : newOpps) {
            
            // Both Primary Contact and Destination are mandatory to check visa rules
            if (opp.Primary_Contact__c == null || String.isBlank(opp.Destination__c)) {
                continue;
            }

            // 3. Determine if this is an Insert or an Update operation
            Boolean isInsert = (oldMap == null);

            if (isInsert) {
                // On Insert: All records passing the null checks above are eligible
                oppIdsToProcess.add(opp.Id);
            } else {
                // On Update: Only trigger the callout if Destination or Primary Contact actually changed
                Opportunity oldOpp = oldMap.get(opp.Id);
                
                Boolean destinationChanged = (opp.Destination__c != oldOpp.Destination__c);
                Boolean ContactChanged    = (opp.Primary_Contact__c != oldOpp.Primary_Contact__c);

                if (destinationChanged || ContactChanged) {
                    oppIdsToProcess.add(opp.Id);
                }
            }
        }

        // 4. Invoke the asynchronous @future method only if at least one record qualified
        if (!oppIdsToProcess.isEmpty()) {
            fetchVisaForOpportunities(oppIdsToProcess);
        }
    }

    /**
     * Asynchronously queries visa requirements from the external org and updates Opportunities.
     * Must remain @future(callout=true) because HTTP callouts cannot run synchronously inside a trigger.
     *
     * param oppIds Set of qualified Opportunity IDs to process
     */
    @future(callout=true)
    public static void fetchVisaForOpportunities(Set<Id> oppIds) {
        // Query Opportunities along with the parent Primary Contact's Passport number
        // Re-verifying null conditions ensures data integrity between the trigger firing and async execution
        List<Opportunity> opps = [
            SELECT Id, Destination__c, Primary_Contact__r.Passport__c
            FROM Opportunity 
            WHERE Id IN :oppIds 
              AND Destination__c != null 
              AND Primary_Contact__c != null
              AND Primary_Contact__r.Passport__c != null
        ];

        // Exit early if no eligible records remain (e.g., if Passport__c on Contact was blank)
        if (opps.isEmpty()) {
            return;
        }

        List<Opportunity> oppsToUpdate = new List<Opportunity>();
        Http http = new Http();

        // Loop through each Opportunity and call the external Visa API
        // Note: Salesforce allows up to 100 callouts per transaction
        for (Opportunity opp : opps) {
            String passport    = opp.Primary_Contact__r.Passport__c;
            String destination = opp.Destination__c;

            // Build the remote SOQL query safely using escapeSingleQuotes to prevent SOQL injection
            String soql = 'SELECT Passport__c, Destination__c, Visa_Required__c, Visa_Type__c, Allowed_Stay__c, Notes__c '
                        + 'FROM Visa__c '
                        + 'WHERE Passport__c = \'' + String.escapeSingleQuotes(passport) + '\' '
                        + 'AND Destination__c = \'' + String.escapeSingleQuotes(destination) + '\' '
                        + 'LIMIT 1';

            // URL-encode the SOQL query and replace '+' with '%20' for proper REST API formatting
            String encodedSoql = EncodingUtil.urlEncode(soql, 'UTF-8').replace('+', '%20');

            // Configure the HTTP GET request using the Named Credential
            HttpRequest req = new HttpRequest();
            req.setEndpoint(NAMED_CREDENTIAL + '/services/data/v60.0/query/?q=' + encodedSoql);
            req.setMethod('GET');
            req.setHeader('Content-Type', 'application/json');
            req.setHeader('Accept', 'application/json');

            try {
                // Execute the callout
                HttpResponse res = http.send(req);

                if (res.getStatusCode() == 200) {
                    // Parse the JSON response payload
                    Map<String, Object> responseMap = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                    List<Object> records = (List<Object>) responseMap.get('records');

                    // If a matching Visa__c record was found, map fields to the Opportunity
                    if (records != null && !records.isEmpty()) {
                        Map<String, Object> visa = (Map<String, Object>) records[0];
                        
                        oppsToUpdate.add(new Opportunity(
                            Id               = opp.Id,
                            Visa_Required__c = Boolean.valueOf(visa.get('Visa_Required__c')),
                            Visa_Type__c     = (String) visa.get('Visa_Type__c'),
                            Allowed_Stay__c  = (String) visa.get('Allowed_Stay__c'),
                            Visa_Notes__c    = (String) visa.get('Notes__c')
                        ));
                    }
                } else {
                    System.debug(LoggingLevel.ERROR, 'Callout failed for Opp ' + opp.Id + ' (' + res.getStatusCode() + '): ' + res.getBody());
                }
            } catch (Exception ex) {
                // Catch callout exceptions (e.g., timeouts) so one failed record doesn't crash the entire batch
                System.debug(LoggingLevel.ERROR, 'Exception during callout for Opp ' + opp.Id + ': ' + ex.getMessage());
            }
        }

        // Perform a single bulk DML update outside the loop
        // Because this runs in a @future context, System.isFuture() will block recursive trigger execution
        if (!oppsToUpdate.isEmpty()) {
            update oppsToUpdate;
        }
    }
}
