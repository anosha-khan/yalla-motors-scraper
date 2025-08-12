import requests
from bs4 import BeautifulSoup
import pandas as pd
from datetime import datetime
import time

def scrape_page(url, headers):
    """Scrape a single page and return unique cars and status code"""
    response = requests.get(url, headers=headers)
    if response.status_code != 200:
        print(f"Failed to retrieve page {url}. Status code: {response.status_code}")
        return {}, response.status_code
    
    soup = BeautifulSoup(response.text, "html.parser")
    all_divs = soup.find_all('div')
    page_cars = {}
    
    for div in all_divs:
        if 'AED' in div.get_text():
            black_link = div.find('a', class_='black-link')
            if black_link:
                href = black_link.get('href', 'No href')
                text = black_link.get_text(strip=True)
                
                if href not in page_cars:
                    page_cars[href] = {
                        'text': text,
                        'href': href
                    }
    
    return page_cars, response.status_code

def scrape_all_pages(base_url, headers):
    """Scrape all pages and return all unique cars"""
    all_unique_cars = {}
    page = 1

    print("Starting to scrape multiple pages...")

    while True:
        if page == 1:
            url = base_url
        else:
            url = f"{base_url}?page={page}"
        
        print(f"Scraping page {page}: {url}")
        
        page_cars, status_code = scrape_page(url, headers)
        
        if status_code != 200:
            print(f"Page {page} returned status code {status_code}. Stopping.")
            break
        
        if not page_cars:
            print(f"No cars found on page {page}. Stopping.")
            break
        
        # Add new unique cars
        new_cars_count = 0
        for href, car_data in page_cars.items():
            if href not in all_unique_cars:
                all_unique_cars[href] = car_data
                new_cars_count += 1
        
        print(f"Found {len(page_cars)} cars on page {page}, {new_cars_count} new unique cars")
        print(f"Total unique cars so far: {len(all_unique_cars)}")
        
        page += 1

    print(f"\nScraping completed!")
    print(f"Total unique cars found: {len(all_unique_cars)}")
    
    return all_unique_cars

# Main execution
base_url = "https://uae.yallamotor.com/used-cars/search"
headers = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
}

# Scrape all pages
all_unique_cars = scrape_all_pages(base_url, headers)

# Convert to CSV
if all_unique_cars:
    # Convert dictionary to list of dictionaries for pandas
    cars_list = list(all_unique_cars.values())
    
    # Create DataFrame
    df = pd.DataFrame(cars_list)
    
    # Generate filename with timestamp
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    filename = f"yallamotor_cars_{timestamp}.csv"
    
    # Save to CSV
    df.to_csv(filename, index=False, encoding='utf-8')
    print(f"\nData saved to: {filename}")
    print(f"Total records saved: {len(cars_list)}")
else:
    print("No data to save")

# Display results
for i, (href, car_data) in enumerate(list(all_unique_cars.items())[:20]):  # Show first 20
    print(f"\n--- Car {i+1} ---")
    print(f"Text: {car_data['text']}")
    print(f"Link: {car_data['href']}")

if len(all_unique_cars) > 20:
    print(f"\n... and {len(all_unique_cars) - 20} more cars")