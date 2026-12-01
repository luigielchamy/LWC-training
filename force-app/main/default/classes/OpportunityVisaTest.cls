@IsTest
private class OpportunityVisaTest {

    private class VisaApiSuccessMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            System.assertEquals('GET', req.getMethod(), 'Expected GET request');

            String endpoint = req.getEndpoint();
            System.assert(endpoint.contains('callout:Target_Org_API'), 'Expected Named Credential endpoint');
            System.assert(endpoint.contains('/services/data/v60.0/query/'), 'Expected REST API v60.0 query path');

            String decodedEndpoint = EncodingUtil.urlDecode(endpoint, 'UTF-8');
            System.assert(decodedEndpoint.contains('FROM Visa__c'), 'Query must target Visa__c in external org');
            System.assert(decodedEndpoint.contains('Passport__c = \'LB\'') || decodedEndpoint.contains('Passport__c=\'LB\''), 
                'Query must filter by Passport LB');
            System.assert(decodedEndpoint.contains('Destination__c = \'FR\'') || decodedEndpoint.contains('Destination__c=\'FR\''), 
                'Query must filter by Destination FR');

            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(200);

            String jsonBody = '{'
                + '"totalSize": 1,'
                + '"done": true,'
                + '"records": ['
                + '  {'
                + '    "attributes": {'
                + '      "type": "Visa__c",'
                + '      "url": "/services/data/v60.0/sobjects/Visa__c/a00000000000001AAA"'
                + '    },'
                + '    "Passport__c": "LB",'
                + '    "Destination__c": "FR",'
                + '    "Visa_Required__c": true,'
                + '    "Visa_Type__c": "Schengen Visa",'
                + '    "Allowed_Stay__c": "90 Days",'
                + '    "Notes__c": "Must apply at French embassy/TLScontact prior to travel"'
                + '  }'
                + ']'
                + '}';
            res.setBody(jsonBody);
            return res;
        }
    }

    private class VisaApiErrorMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setHeader('Content-Type', 'application/json');
            res.setStatusCode(500);
            res.setBody('[{"message":"Internal Server Error","errorCode":"UNKNOWN_EXCEPTION"}]');
            return res;
        }
    }

    @TestSetup
    static void setupTestData() {
        // 1. Create a test Account to satisfy the Opportunity validation rule
        Account acc = new Account(
            Name = 'Haddad Family Travel'
        );
        insert acc;

        // 2. Create the test Contact linked to that Account
        Contact contact = new Contact(
            FirstName   = 'Karim',
            LastName    = 'Haddad',
            AccountId   = acc.Id,
            Passport__c = 'LB'
        );
        insert contact;
    }

    @IsTest
    static void testOpportunityInsertSuccess() {
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Contact contact = [SELECT Id FROM Contact LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new VisaApiSuccessMock());

        Test.startTest();
        Opportunity opp = new Opportunity(
            Name                = 'Paris Trip - LB to FR',
            AccountId           = acc.Id,      // Satisfies the Account Name validation rule
            StageName           = 'Prospecting',
            CloseDate           = Date.today().addDays(30),
            Primary_Contact__c = contact.Id,
            Trip_Type__c = 'One Way',
            Departure_Date__c = Date.newInstance(2026, 12, 10),
            Primary_Passport__c = 'LB',
            Destination__c      = 'FR'
        );
        insert opp;
        Test.stopTest();

        Opportunity updatedOpp = [
            SELECT Visa_Required__c, Visa_Type__c, Allowed_Stay__c, Visa_Notes__c
            FROM Opportunity
            WHERE Id = :opp.Id
        ];

        System.assertEquals(true, updatedOpp.Visa_Required__c, 'Visa_Required__c should be updated to true');
        System.assertEquals('Schengen Visa', updatedOpp.Visa_Type__c, 'Visa_Type__c should match mock response');
        System.assertEquals('90 Days', updatedOpp.Allowed_Stay__c, 'Allowed_Stay__c should match mock response');
        System.assertEquals('Must apply at French embassy/TLScontact prior to travel', updatedOpp.Visa_Notes__c, 
            'Visa_Notes__c on Opportunity should match Notes__c from Visa__c');
    }

    @IsTest
    static void testOpportunityUpdateDestination() {
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Contact contact = [SELECT Id FROM Contact LIMIT 1];

        Opportunity opp = new Opportunity(
            Name                = 'Unassigned Destination Trip',
            AccountId           = acc.Id,      // Satisfies the Account Name validation rule
            StageName           = 'Prospecting',
            CloseDate           = Date.today().addDays(30),
            Primary_Contact__c = contact.Id,
            Trip_Type__c = 'One Way',
            Departure_Date__c = Date.newInstance(2026, 12, 10),
            Primary_Passport__c = 'LB',
            Destination__c      = 'FR'
        );
        insert opp;

        Test.setMock(HttpCalloutMock.class, new VisaApiSuccessMock());

        Test.startTest();
        opp.Destination__c = 'FR';
        update opp;
        Test.stopTest();

        Opportunity updatedOpp = [
            SELECT Visa_Required__c, Visa_Type__c, Allowed_Stay__c, Visa_Notes__c
            FROM Opportunity
            WHERE Id = :opp.Id
        ];

        System.assertEquals(true, updatedOpp.Visa_Required__c, 'Visa Required should populate when Destination is added');
        System.assertEquals('Schengen Visa', updatedOpp.Visa_Type__c, 'Visa Type should populate when Destination is added');
    }

    @IsTest
    static void testOpportunityApiErrorHandling() {
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Contact contact = [SELECT Id FROM Contact LIMIT 1];

        Test.setMock(HttpCalloutMock.class, new VisaApiErrorMock());

        Test.startTest();
        Opportunity opp = new Opportunity(
            Name                = 'Error Handling Trip',
            AccountId           = acc.Id,      // Satisfies the Account Name validation rule
            StageName           = 'Prospecting',
            CloseDate           = Date.today().addDays(30),
            Primary_Contact__c = contact.Id,
            Trip_Type__c = 'One Way',
            Departure_Date__c = Date.newInstance(2026, 12, 10),
            Primary_Passport__c = 'LB',
            Destination__c      = 'FR'
        );
        insert opp;
        Test.stopTest();

        Opportunity queriedOpp = [
            SELECT Visa_Required__c, Visa_Type__c
            FROM Opportunity
            WHERE Id = :opp.Id
        ];

        System.assertEquals(null, queriedOpp.Visa_Type__c, 'Visa Type should remain null when API fails');
    }
}
