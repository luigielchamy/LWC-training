public with sharing class PackageBuilderController {
    /**
     * Checks whether the Opportunity already has saved Opportunity Line Items.
     */
    @AuraEnabled(cacheable=true)
    public static Boolean hasExistingPackageItems(Id opportunityId) {
        if (opportunityId == null) {
            return false;
        }
        Integer itemCount = [
            SELECT COUNT() 
            FROM OpportunityLineItem 
            WHERE OpportunityId = :opportunityId
        ];
        return itemCount > 0;
    }

    /**
     * Retrieves all active Price Books for the UI selector dropdown.
     */
    @AuraEnabled(cacheable=true)
    public static List<Pricebook2> getActivePricebooks() {
        return [
            SELECT Id, Name, IsStandard 
            FROM Pricebook2 
            WHERE IsActive = true 
            ORDER BY IsStandard DESC, Name ASC
        ];
    }

    /**
     * Retrieves active items from the catalog under the specified Price Book.
     */
    @AuraEnabled(cacheable=true)
    public static List<ProductWrapper> getAvailableInventory(Id pricebookId) {
        List<ProductWrapper> wrapperList = new List<ProductWrapper>();
        if (pricebookId == null) {
            return wrapperList;
        }
        
        List<PricebookEntry> entries = [
            SELECT Id, Product2Id, Product2.Name, Product2.Family, Product2.ProductCode, UnitPrice 
            FROM PricebookEntry 
            WHERE Pricebook2Id = :pricebookId 
              AND IsActive = true 
              AND Product2.IsActive = true
        ];
        
        for (PricebookEntry pbe : entries) {
            ProductWrapper w = new ProductWrapper();
            w.productId = pbe.Product2Id;
            w.pricebookEntryId = pbe.Id;
            w.productName = pbe.Product2.Name;
            w.productFamily = pbe.Product2.Family;
            w.productCode = pbe.Product2.ProductCode;
            w.standardPrice = pbe.UnitPrice;
            wrapperList.add(w);
        }
        return wrapperList;
    }

    /**
     * Commits the package into the Opportunity's product using the selected Price Book.
     */
    @AuraEnabled
    public static void savePackageItems(Id opportunityId, Id pricebookId, String itemsJson) {
        List<SelectedPackageItem> selectedItems = (List<SelectedPackageItem>) JSON.deserialize(itemsJson, List<SelectedPackageItem>.class);
        
        Opportunity opp = [SELECT Id, Pricebook2Id FROM Opportunity WHERE Id = :opportunityId LIMIT 1];
        
        // Assign the chosen Price Book if not already set or if it differs
        if (opp.Pricebook2Id == null || opp.Pricebook2Id != pricebookId) {
            opp.Pricebook2Id = pricebookId;
            update opp;
        }

        List<OpportunityLineItem> linesToInsert = new List<OpportunityLineItem>();
        
        for (SelectedPackageItem item : selectedItems) {
            OpportunityLineItem line = new OpportunityLineItem();
            line.OpportunityId = opportunityId;
            line.PricebookEntryId = item.pricebookEntryId;
            line.Quantity = item.quantity;
            line.UnitPrice = item.supplierCost + item.agencyMarkup + item.taxes;
            line.Description = 'Custom Itinerary Package Component. Raw Base Cost: ' + item.supplierCost + ' | Markup: ' + item.agencyMarkup;
            linesToInsert.add(line);
        }
        
        if (!linesToInsert.isEmpty()) {
            insert linesToInsert;
        }
    }

    public class ProductWrapper {
        @AuraEnabled public Id productId {get;set;}
        @AuraEnabled public Id pricebookEntryId {get;set;}
        @AuraEnabled public String productName {get;set;}
        @AuraEnabled public String productFamily {get;set;}
        @AuraEnabled public String productCode {get;set;}
        @AuraEnabled public Decimal standardPrice {get;set;}
    }

    public class SelectedPackageItem {
        public Id pricebookEntryId {get;set;}
        public Integer quantity {get;set;}
        public Decimal supplierCost {get;set;}
        public Decimal agencyMarkup {get;set;}
        public Decimal taxes {get;set;}
    }
}
