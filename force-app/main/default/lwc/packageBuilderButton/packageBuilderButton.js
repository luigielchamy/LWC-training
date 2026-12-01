import { LightningElement, api, wire, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { refreshApex } from '@salesforce/apex';
import { RefreshEvent } from 'lightning/refresh';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';
import getActivePricebooks from '@salesforce/apex/PackageBuilderController.getActivePricebooks';
import getAvailableInventory from '@salesforce/apex/PackageBuilderController.getAvailableInventory';
import savePackageItems from '@salesforce/apex/PackageBuilderController.savePackageItems';
import hasExistingPackageItems from '@salesforce/apex/PackageBuilderController.hasExistingPackageItems';

export default class PackageBuilderButton extends LightningElement {
    @api recordId;

    //Lock the builder if needed
    @track isBuilderLocked = false;
    wiredPackageStatusResult;

    //inventory needed
    @track availableInventory = [];
    @track packageItems = [];
    
    // Filter state properties
    @track pricebookOptions = [];
    @track selectedPricebookId;
    @track categoryOptions = [{ label: 'All Categories', value: 'ALL' }];
    @track selectedCategory = 'ALL';
    @track searchKeyword = '';

    //Pagination
    @track currentPage = 1;
    pageSize = 4;

    rawInventoryData = [];

    //Wire the check to automatically run on load and whenever Opportunity products change
    @wire(hasExistingPackageItems, { opportunityId: '$recordId' })
    wiredPackageStatus(result) {
        this.wiredPackageStatusResult = result;
        if (result.data !== undefined) {
            this.isBuilderLocked = result.data;
        } else if (result.error) {
            this.showToast('Error', 'Unable to verify existing booking package status.', 'error');
        }
    }

    // Fetches active Price Books on load and defaults to the Standard Price Book
    @wire(getActivePricebooks)
    wiredPricebooks({ error, data }) {
        if (data) {
            this.pricebookOptions = data.map(pb => ({
                label: pb.Name,
                value: pb.Id
            }));
            if (data.length > 0 && !this.selectedPricebookId) {
                const standardPb = data.find(pb => pb.IsStandard);
                this.selectedPricebookId = standardPb ? standardPb.Id : data[0].Id;
            }
        } else if (error) {
            this.showToast('Error Loading Price Books', 'Failed to retrieve active Price Books.', 'error');
        }
    }

    // Loads available catalog products whenever the selected Price Book changes
    @wire(getAvailableInventory, { pricebookId: '$selectedPricebookId' })
    wiredInventory({ error, data }) {
        if (data) {
            this.rawInventoryData = data;
            this.buildCategoryOptions(data);
            this.applyFilters();
        } else if (error) {
            this.showToast('Error Loading Inventory', 'Failed to retrieve active item catalog assets.', 'error');
        }
    }

    // Extracts unique Product Families from the inventory to populate the category dropdown
    buildCategoryOptions(inventory) {
        const families = new Set();
        inventory.forEach(item => {
            if (item.productFamily) {
                families.add(item.productFamily);
            }
        });

        const options = [{ label: 'All Categories', value: 'ALL' }];
        Array.from(families).sort().forEach(family => {
            options.push({ label: family, value: family });
        });
        this.categoryOptions = options;
    }

    // Updates the selected category filter and refreshes the displayed catalog
    handleCategoryChange(event) {
        this.selectedCategory = event.detail.value;
        this.currentPage = 1;
        this.applyFilters();
    }

    // Updates the keyword search term and refreshes the displayed catalog
    handleSearchChange(event) {
        this.searchKeyword = event.target.value.toLowerCase();
        this.currentPage = 1;
        this.applyFilters();
    }

    // Filters rawInventoryData by both the selected category and keyword search term
    applyFilters() {
        this.availableInventory = this.rawInventoryData.filter(item => {
            const matchesCategory = 
                this.selectedCategory === 'ALL' || 
                item.productFamily === this.selectedCategory;

            const nameMatch = item.productName && item.productName.toLowerCase().includes(this.searchKeyword);
            const codeMatch = item.productCode && item.productCode.toLowerCase().includes(this.searchKeyword);
            const matchesKeyword = !this.searchKeyword || nameMatch || codeMatch;

            return matchesCategory && matchesKeyword;
        });
    }

    // -------------------------------- Pagination Getters & Handlers ------------------------------
    // Calculates the total number of pages based on filtered inventory size, defaulting to 1 if empty
    get totalPages() {
        return Math.ceil(this.availableInventory.length / this.pageSize) || 1;
    }

    // Slices the filtered inventory array to return only the 10 items for the active page
    get paginatedInventory() {
        const start = (this.currentPage - 1) * this.pageSize;
        const end = start + this.pageSize;
        return this.availableInventory.slice(start, end);
    }

    // Returns true when viewing the first page to disable the Previous button
    get isFirstPage() {
        return this.currentPage <= 1;
    }

    // Returns true when viewing the final page to disable the Next button
    get isLastPage() {
        return this.currentPage >= this.totalPages;
    }

    // Determines whether pagination controls should display (only when items exceed the page limit)
    get showPagination() {
        return this.availableInventory.length > this.pageSize;
    }

    // Decrements the current page number to show the previous batch of items
    handlePreviousPage() {
        if (!this.isFirstPage) {
            this.currentPage -= 1;
        }
    }

    // Increments the current page number to show the next batch of items
    handleNextPage() {
        if (!this.isLastPage) {
            this.currentPage += 1;
        }
    }

    //---------------------------------------------------------------------------------------------

    // Lifecycle hook that logs the bound Opportunity ID when the component initializes
    connectedCallback() {
        console.log('VGTS Layout Workspace successfully bound to Opportunity ID: ' + this.recordId);
    }

    // Switches the active Price Book, resets filters, and clears conflicting workspace items
    handlePricebookChange(event) {
        this.selectedPricebookId = event.detail.value;
        // Reset filters when switching Price Books
        this.selectedCategory = 'ALL';
        this.searchKeyword = '';
        this.currentPage = 1;

        if (this.packageItems.length > 0) {
            this.clearWorkspace();
            this.showToast('Price Book Changed', 'Current workspace items were cleared to match the new Price Book.', 'info');
        }
    }

    // Appends a selected catalog item into the itinerary workspace if not already added
    handleAddItem(event) {
        const pbeId = event.target.dataset.id;
        const match = this.rawInventoryData.find(item => item.pricebookEntryId === pbeId);

        if (this.packageItems.some(item => item.pricebookEntryId === pbeId)) {
            this.showToast('Notice', 'This service asset has already been appended into your itinerary configuration.', 'info');
            return;
        }

        this.packageItems = [...this.packageItems, {
            pricebookEntryId: match.pricebookEntryId,
            productName: match.productName,
            quantity: 1,
            supplierCost: match.standardPrice,
            agencyMarkup: 0,
            taxes: 0,
            retailPrice: match.standardPrice
        }];
    }

    // Removes a single item from the itinerary workspace by its array index
    handleRemoveItem(event) {
        const indexToRemove = parseInt(event.target.dataset.index, 10);
        this.packageItems = this.packageItems.filter((_, index) => index !== indexToRemove);
    }

    // Clears all items from the workspace and displays an informational toast notification
    handleClearWorkspace() {
        this.clearWorkspace();
        this.showToast('Cleared', 'All items have been removed from the current workspace config.', 'info');
    }

    // Recalculates an item's retail price whenever cost, markup, tax, or quantity changes
    handlePricingChange(event) {
        const index = event.target.dataset.index;
        const fieldName = event.target.name;
        const updatedVal = parseFloat(event.target.value) || 0;

        let items = [...this.packageItems];
        items[index][fieldName] = updatedVal;

        const cost = items[index].supplierCost;
        const markup = items[index].agencyMarkup;
        const tax = items[index].taxes;
        const qty = items[index].quantity;

        items[index].retailPrice = (cost + markup + tax) * qty;
        this.packageItems = items;
    }

    // Computes the grand total retail price across all items currently in the workspace
    get totalPackagePrice() {
        return this.packageItems.reduce((total, item) => total + (item.retailPrice || 0), 0);
    }

    // Serializes the configured items and calls Apex to save them as Opportunity Line Items
    handleSavePackage() {
        const payload = JSON.stringify(this.packageItems);

        savePackageItems({
            opportunityId: this.recordId,
            pricebookId: this.selectedPricebookId,
            itemsJson: payload
        })
            .then(() => {
                this.showToast('Success', 'Package itinerary successfully synced to opportunity transactions.', 'success');
                this.clearWorkspace();
                this.isBuilderLocked = true;
                //refresh the overall page view and other custom components
                this.dispatchEvent(new RefreshEvent());
                // Notifies Lightning Data Service to reload the Opportunity record fields and related lists
                getRecordNotifyChange([{ recordId: this.recordId }]);
                // Re-runs the wired Apex check to confirm the saved package status in the database
                return refreshApex(this.wiredPackageStatusResult);
            })
            .catch(error => {
                this.showToast('Error Saving Package', error.body.message, 'error');
            });
    }

    // Resets the workspace itinerary array back to empty
    clearWorkspace() {
        this.packageItems = [];
    }

    // Helper method to dispatch Salesforce toast notifications to the UI
    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
