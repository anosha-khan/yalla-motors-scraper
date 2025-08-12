require 'net/http'
require 'nokogiri'
require 'csv'
require 'json'
require 'time'
require 'uri'

class YallaMotorScraper
  def initialize
    @base_url = "https://uae.yallamotor.com/used-cars/search"
    @headers = {
      'User-Agent' => 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36'
    }
  end

  def scrape_page(url, retries = 3)
    """Scrape a single page and return unique cars and status code"""
    attempt = 0
    
    while attempt < retries
      begin
        uri = URI(url)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = true
        http.read_timeout = 30
        http.open_timeout = 30
        
        request = Net::HTTP::Get.new(uri)
        @headers.each { |key, value| request[key] = value }
        
        response = http.request(request)
        
        if response.code == '200'
          break
        else
          puts "Attempt #{attempt + 1}: Failed to retrieve page #{url}. Status code: #{response.code}"
          if attempt < retries - 1
            sleep(2 ** attempt)  # Exponential backoff
          end
        end
      rescue => e
        puts "Attempt #{attempt + 1}: Error retrieving page #{url}: #{e.message}"
        if attempt < retries - 1
          sleep(2 ** attempt)
        end
        response = nil
      end
      
      attempt += 1
    end
    
    if !response || response.code != '200'
      final_code = response ? response.code.to_i : 0
      puts "All attempts failed for page #{url}. Final status code: #{final_code}"
      return {}, final_code
    end
    
    puts "Response received (#{response.body.length} bytes). Parsing HTML..."
    doc = Nokogiri::HTML(response.body)
    all_divs = doc.css('div')
    puts "Found #{all_divs.length} div elements. Searching for cars..."
    page_cars = {}
    
    all_divs.each do |div|
      if div.text.include?('AED')
        black_link = div.css('a.black-link').first
        if black_link
          href = black_link['href'] || 'No href'
          text = black_link.text.strip
          
          puts "Found car: #{text} -> #{href}" # Debug print
          
          unless page_cars.key?(href)
            page_cars[href] = {
              'text' => text,
              'href' => href
            }
            puts "  Added as new unique car" # Debug print
          else
            puts "  Skipped (duplicate)" # Debug print
          end
        end
      end
    end
    
    return page_cars, response.code.to_i
  end

  def scrape_all_pages
    """Scrape all pages and return all unique cars"""
    all_unique_cars = {}
    page = 1

    puts "Starting to scrape multiple pages..."

    loop do
      url = page == 1 ? @base_url : "#{@base_url}?page=#{page}"
      
      puts "\n" + "="*50
      puts "Scraping page #{page}: #{url}"
      puts "="*50
      
      page_cars, status_code = scrape_page(url)
      
      if status_code != 200
        puts "Page #{page} returned status code #{status_code}. Stopping."
        break
      end
      
      if page_cars.empty?
        puts "No cars found on page #{page}. Stopping."
        break
      end
      
      # Add new unique cars
      new_cars_count = 0
      page_cars.each do |href, car_data|
        unless all_unique_cars.key?(href)
          all_unique_cars[href] = car_data
          new_cars_count += 1
        end
      end
      
      puts "Found #{page_cars.length} cars on page #{page}, #{new_cars_count} new unique cars"
      puts "Total unique cars so far: #{all_unique_cars.length}"
      
      # Add delay between pages to be respectful
      sleep(1) if page > 1
      
      page += 1
    end

    puts "\nScraping completed!"
    puts "Total unique cars found: #{all_unique_cars.length}"
    
    all_unique_cars
  end

  def save_to_csv(cars_data)
    """Convert cars data to CSV"""
    return if cars_data.empty?
    
    # Convert hash to array of values
    cars_list = cars_data.values
    
    # Generate filename with timestamp
    timestamp = Time.now.strftime("%Y%m%d_%H%M%S")
    filename = "yallamotor_cars_#{timestamp}.csv"
    
    # Save to CSV
    CSV.open(filename, 'w', write_headers: true, headers: cars_list.first.keys) do |csv|
      cars_list.each { |car| csv << car.values }
    end
    
    puts "\nData saved to: #{filename}"
    puts "Total records saved: #{cars_list.length}"
    
    filename
  end

  def display_results(cars_data, limit = 20)
    """Display first N cars"""
    cars_data.first(limit).each_with_index do |(href, car_data), index|
      puts "\n--- Car #{index + 1} ---"
      puts "Text: #{car_data['text']}"
      puts "Link: #{car_data['href']}"
    end
    
    if cars_data.length > limit
      puts "\n... and #{cars_data.length - limit} more cars"
    end
  end

  def run
    """Main execution method"""
    # Scrape all pages
    all_unique_cars = scrape_all_pages
    
    # Save to CSV
    if all_unique_cars.any?
      save_to_csv(all_unique_cars)
      display_results(all_unique_cars)
    else
      puts "No data to save"
    end
    
    all_unique_cars
  end
end

# Main execution
if __FILE__ == $0
  scraper = YallaMotorScraper.new
  scraper.run
end