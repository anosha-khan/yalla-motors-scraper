# YallaMotor Car Details Scraper - Ruby Version

A Ruby implementation of the YallaMotor car details scraper with identical functionality to the Python version.

## Features

- ✅ **Complete Car Data Extraction**: Make, model, year, price, mileage, specifications
- ✅ **API-based Phone Number Extraction**: Direct API calls for seller contact information
- ✅ **High-Quality Image URLs**: Extract all car photos from listings
- ✅ **JSON Output**: Structured data export
- ✅ **Error Handling**: Robust error handling and retry logic
- ✅ **Rate Limiting**: Respectful delays between requests

## Installation

### Prerequisites
- Ruby 2.7+ 
- Bundler gem

### Install Dependencies

```bash
# Install bundler if not already installed
gem install bundler

# Install project dependencies
bundle install
```

### Manual Gem Installation (Alternative)
```bash
gem install nokogiri json csv
```

## Usage

### Basic Usage

```bash
ruby car_details.rb
```

### Programmatic Usage

```ruby
require_relative 'car_details'

scraper = CarDetailsScraper.new

# Extract single car details
car_data = scraper.get_car_details('https://uae.yallamotor.com/used-cars/jeep/compass/2019/used-jeep-compass-2019-dubai-1759422')

# Extract multiple cars
car_urls = [
  'https://uae.yallamotor.com/used-cars/jeep/compass/2019/used-jeep-compass-2019-dubai-1759422',
  'https://uae.yallamotor.com/used-cars/dodge/charger/2018/used-dodge-charger-2018-dubai-1744375'
]

all_car_data = scraper.extract_multiple_cars(car_urls)

# Save to JSON
scraper.save_car_details_to_json(all_car_data, 'my_cars.json')
```

## Configuration

### Delay Between Requests
```ruby
# Extract with 2 second delay between requests
all_car_data = scraper.extract_multiple_cars(car_urls, 2.0)
```

### Custom Headers
```ruby
scraper = CarDetailsScraper.new
# Headers are set automatically in the constructor
```

## Data Structure

Each car record contains:

```ruby
{
  'url' => 'https://uae.yallamotor.com/used-cars/...',
  'make' => 'Toyota',
  'model' => 'Camry',
  'trim_version' => '2.5L SE',
  'year' => 2020,
  'price' => 65000,
  'mileage' => 45000,
  'engine_capacity' => 2500,
  'fuel_type' => 'Petrol',
  'assembly' => 'GCC Specs',
  'id' => 1234567,
  'mobile_number' => '+971501234567',
  'transmission' => 'Automatic',
  'color' => 'White',
  'pictures' => ['https://img1.url', 'https://img2.url'],
  'location' => 'Dubai',
  'drive_type' => 'Front Wheel Drive',
  'cylinders' => 4,
  'doors' => 4,
  'body_style' => 'Sedan',
  'seating_capacity' => '5 Seater',
  'accident_history' => 'No Accident'
}
```

## Key Differences from Python Version

### Ruby-Specific Implementations:

1. **HTTP Requests**: Uses `Net::HTTP` instead of `requests`
2. **HTML Parsing**: Uses `Nokogiri` instead of `BeautifulSoup`
3. **CSV Reading**: Uses Ruby's built-in `CSV` library
4. **JSON Handling**: Uses Ruby's built-in `JSON` library
5. **Class Structure**: Organized as a `CarDetailsScraper` class
6. **Error Handling**: Ruby-style exception handling with `rescue`

### Method Naming:
- Ruby snake_case convention (`extract_car_details` vs `extractCarDetails`)
- Ruby-style boolean methods and accessors

### Data Types:
- Ruby Hash instead of Python dict
- Ruby Array instead of Python list
- Automatic string/integer conversion with `.to_i`, `.to_s`

## Performance

- **Memory Efficient**: No browser automation overhead
- **Fast Execution**: Pure HTTP requests with Nokogiri parsing
- **Scalable**: Can handle thousands of car URLs
- **Rate Limited**: Respectful 1.5-second delays between requests

## Error Handling

- Network request failures
- HTML parsing errors
- API response errors
- Invalid URLs
- Missing data fields

All errors are logged and continue processing remaining cars.

## Dependencies

- `nokogiri` - HTML/XML parsing (equivalent to BeautifulSoup)
- `json` - JSON parsing and generation
- `csv` - CSV file reading
- `net/http` - HTTP requests (built-in)
- `uri` - URL parsing (built-in)
- `time` - Timestamps and delays (built-in)

## License

MIT License - Same as Python version