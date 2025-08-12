import requests
from bs4 import BeautifulSoup
import re
import json
from typing import Dict, List, Optional
import time
import pandas as pd
from datetime import datetime

def get_car_details(url: str, headers: Optional[Dict] = None) -> Dict:
    if headers is None:
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
        }
    
    try:
        response = requests.get(url, headers=headers)
        response.raise_for_status()
        
        soup = BeautifulSoup(response.text, 'html.parser')
        car_data = create_empty_car_data(url)
        car_data['id'] = extract_car_id_from_url(url)
        extract_basic_info_from_meta(soup, car_data)
        car_data['price'] = extract_price(soup)
        extract_specifications(soup, car_data)
        car_data['mobile_number'] = extract_mobile_number_with_requests(car_data['id'], headers)
        car_data['pictures'] = extract_pictures(soup)
        return car_data
        
    except requests.RequestException as e:
        print(f"Error fetching URL {url}: {e}")
        return {'url': url, 'error': str(e)}
    except Exception as e:
        print(f"Error processing car details for {url}: {e}")
        return {'url': url, 'error': str(e)}

def create_empty_car_data(url: str) -> Dict:
    return {
        'url': url,
        'make': '',
        'model': '',
        'trim_version': '',
        'year': '',
        'price': '',
        'mileage': '',
        'engine_capacity': '',
        'fuel_type': '',
        'assembly': '',
        'id': '',
        'mobile_number': '',
        'transmission': '',
        'color': '',
        'pictures': []
    }

def extract_car_id_from_url(url: str) -> int:
    match = re.search(r'-(\d+)$', url)
    if match:
        try:
            return int(match.group(1))
        except ValueError:
            pass
    return 0

def extract_basic_info_from_meta(soup: BeautifulSoup, car_data: Dict) -> None:
    h1 = soup.find('h1', class_='font24')
    if h1:
        h1_text = h1.get_text().strip()
        h1_parts = [w for w in h1_text.split() if w.lower() not in {'new', 'old', 'used', 'car'}]

        year = None
        if h1_parts and h1_parts[-1].isdigit() and len(h1_parts[-1]) == 4:
            year = h1_parts[-1]
            h1_parts = h1_parts[:-1]
        
        if h1_parts:
            car_data['make'] = h1_parts[0]
        if len(h1_parts) > 1:
            car_data['model'] = h1_parts[1]
        if len(h1_parts) > 2:
            car_data['trim_version'] = ' '.join(h1_parts[2:])
        if year:
            car_data['year'] = int(year)

def extract_price(soup: BeautifulSoup) -> int:
    price = soup.find('span', class_='font28 font-b')
    if price:
        price_text = price.get_text().replace(',', '').strip()
        price_digits = re.sub(r'[^\d]', '', price_text)
        if price_digits:
            try:
                return int(price_digits)
            except ValueError:
                pass
    return 0

def extract_specifications(soup: BeautifulSoup, car_data: Dict) -> None:
    extract_vehicle_highlights(soup, car_data)
    extract_car_details_table(soup, car_data)

def extract_vehicle_highlights(soup: BeautifulSoup, car_data: Dict) -> None:
    highlight_boxes = soup.find_all('div', class_='box1')
    
    for box in highlight_boxes:
        label_element = box.find('div', class_='font10 color-gray text-center')
        value_element = box.find('div', class_='font14 text-center font-b m2t') or box.find('div', class_='font14 text-center font-b m2t color-blue')
        
        if label_element and value_element:
            label = label_element.get_text(strip=True).lower()
            value = value_element.get_text(strip=True)
            
            if not value:
                continue
                
            if 'model year' in label and not car_data.get('year'):
                try:
                    car_data['year'] = int(value)
                except ValueError:
                    pass
                    
            elif 'kilometers' in label and not car_data.get('mileage'):
                mileage_match = re.search(r'(\d{1,3}(?:,\d{3})*)', value)
                if mileage_match:
                    try:
                        car_data['mileage'] = int(mileage_match.group(1).replace(',', ''))
                    except ValueError:
                        pass
                        
            elif 'transmission' in label and not car_data.get('transmission'):
                car_data['transmission'] = value
                
            elif 'fuel type' in label and not car_data.get('fuel_type'):
                car_data['fuel_type'] = value
                
            elif 'exterior color' in label and not car_data.get('color'):
                car_data['color'] = value
                    
            elif 'regional specs' in label and not car_data.get('assembly'):
                car_data['assembly'] = value

def extract_car_details_table(soup: BeautifulSoup, car_data: Dict) -> None:
    detail_rows = soup.find_all('div', class_='row is-m is-compact')
    
    for row in detail_rows:
        label_col = row.find('div', class_='col is-7 p0')
        value_col = row.find('div', class_='col is-5 p0 font-b')
        
        if label_col and value_col:
            label = label_col.get_text(strip=True).lower()
            value = value_col.get_text(strip=True)
            
            if not value or not label:
                continue
                
            if 'model year' in label and not car_data.get('year'):
                try:
                    car_data['year'] = int(value)
                except ValueError:
                    pass
                    
            elif 'kilometers' in label and not car_data.get('mileage'):
                mileage_match = re.search(r'(\d{1,3}(?:,\d{3})*)', value)
                if mileage_match:
                    try:
                        car_data['mileage'] = int(mileage_match.group(1).replace(',', ''))
                    except ValueError:
                        pass
                        
            elif 'engine capacity' in label and not car_data.get('engine_capacity'):
                engine_match = re.search(r'(\d+)', value)
                if engine_match:
                    try:
                        car_data['engine_capacity'] = int(engine_match.group(1))
                    except ValueError:
                        pass
                        
            elif 'transmission' in label and not car_data.get('transmission'):
                car_data['transmission'] = value
                
            elif 'fuel type' in label and not car_data.get('fuel_type'):
                car_data['fuel_type'] = value

def extract_mobile_number_with_requests(car_id: int, headers: Optional[Dict] = None) -> str:
    if headers is None:
        headers = {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
        }
    try:
        api_url = f"https://uae.yallamotor.com/used_cars/used_car_whatsapp_lead_recording?id={car_id}&lead_source=used_cars_vdp_desktop"
        print(f"API call for car ID {car_id}: {api_url}")
        
        response = requests.get(api_url, headers=headers)
        response.raise_for_status()
        
        # Parse JSON response
        data = response.json()
        print(f"API Response success: {data.get('success', 'Unknown')}")
        
        # Extract phone number from JSON response
        if 'used_car' in data:
            used_car = data['used_car']
            
            # Try mobile field first
            if 'mobile' in used_car and used_car['mobile']:
                phone = used_car['mobile']
                print(f"Phone extracted from API mobile field: {phone}")
                return phone
                
            # Try whatsapp_number field
            elif 'whatsapp_number' in used_car and used_car['whatsapp_number']:
                phone = used_car['whatsapp_number']
                print(f"Phone extracted from API whatsapp_number field: {phone}")
                return phone
                
            # Try seller phone from associated_data
            elif 'associated_data' in used_car:
                try:
                    import json
                    associated_data = json.loads(used_car['associated_data'])
                    if 'en' in associated_data and 'user' in associated_data['en']:
                        user_phone = associated_data['en']['user'].get('phone')
                        if user_phone:
                            print(f"Phone extracted from API user data: {user_phone}")
                            return user_phone
                except:
                    pass
        
    except requests.RequestException as e:
        print(f"API request failed for car ID {car_id}: {e}")
    except ValueError as e:
        print(f"Failed to parse JSON response for car ID {car_id}: {e}")
    except Exception as e:
        print(f"Phone extraction failed for car ID {car_id}: {e}")
    
    return ''

def extract_pictures(soup: BeautifulSoup) -> List[str]:
    pictures = []

    slick_divs = soup.find_all(
        "div",
        class_="img-nav-ym",
        attrs={"data-src": True}
    )

    for div in slick_divs:
        src = div.get("data-src")
        if src and src.startswith("http"):
            if src not in pictures:
                pictures.append(src)

    if not pictures:
        slick_img_divs = soup.find_all("div", class_="img-nav-ym")
        for div in slick_img_divs:
            img = div.find("img")
            if img:
                src = img.get("src") or img.get("data-src")
                if src and src.startswith("http"):
                    if src not in pictures:
                        pictures.append(src)

    return pictures

def extract_multiple_cars(car_urls: List[str], delay: float = 1.0) -> List[Dict]:
    results = []
    
    headers = {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
    }
    
    for i, url in enumerate(car_urls):
        print(f"Processing car {i+1}/{len(car_urls)}: {url}")
        
        try:
            car_data = get_car_details(url, headers)
            
            print(f"Extracted data for {url}:")
            for k, v in car_data.items():
                print(f"  {k}: {v}")
            print("-" * 40)
            
            results.append(car_data)
            
        except Exception as e:
            print(f"Error processing {url}: {e}")
            error_data = create_empty_car_data(url)
            error_data['error'] = str(e)
            results.append(error_data)
        
        # Add delay to be respectful to the server
        if delay > 0 and i < len(car_urls) - 1:
            time.sleep(delay)
    
    return results

def save_car_details_to_json(car_details: List[Dict], filename: str = None) -> None:
    """Save car details to JSON file."""
    
    if not filename:
        timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        filename = f"car_details_{timestamp}.json"
    
    # Save as pretty-printed JSON
    with open(filename, 'w', encoding='utf-8') as f:
        json.dump(car_details, f, indent=2, ensure_ascii=False)
    
    print(f"Car details saved to: {filename}")
    print(f"Total records saved: {len(car_details)}")

# Example usage
if __name__ == "__main__":
    input_csv = "yallamotor_cars_20250807_171922.csv"
    df = pd.read_csv(input_csv)
    all_urls = df['href'].dropna().tolist()
 
    base_url = "https://uae.yallamotor.com"
    car_urls = [base_url + url if not url.startswith('http') else url for url in all_urls]

    print(f"Testing requests-only API-based phone extraction with 5 cars from different sections...")

    all_car_data = extract_multiple_cars(car_urls, delay=1.5)

    save_car_details_to_json(all_car_data)